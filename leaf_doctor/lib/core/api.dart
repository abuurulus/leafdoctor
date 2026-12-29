/// The server your supervisor asked for: the phone sends the photo, the server decides,
/// and questions to an expert pass through it. See server/app/main.py for the other side.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'verdict.dart';

class ServerAnswer {
  final String caseId, accessKey, message, modelVersion;
  final Verdict verdict;
  final List<Candidate> top;
  final Map<String, dynamic>? advice;
  ServerAnswer(this.caseId, this.accessKey, this.verdict, this.top, this.advice, this.message, this.modelVersion);
}

class Message {
  final String sender, body;
  final DateTime at;
  Message(this.sender, this.body, this.at);
  factory Message.fromJson(Map<String, dynamic> j) => Message(j['sender'] as String, j['body'] as String,
      DateTime.fromMillisecondsSinceEpoch(((j['created'] as num) * 1000).round()));
}

class ApiException implements Exception {
  final int? status;
  final String detail;
  ApiException(this.status, this.detail);
  @override
  String toString() => 'ApiException($status): $detail';
}

class LeafApi {
  LeafApi(this.baseUrl, {http.Client? client}) : _c = client ?? http.Client();
  final String baseUrl;
  final http.Client _c;
  static const timeout = Duration(seconds: 25);

  Uri _u(String p) => Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}$p');

  Future<bool> reachable() async {
    try {
      final r = await _c.get(_u('/health')).timeout(const Duration(seconds: 5));
      return r.statusCode == 200 && (jsonDecode(r.body) as Map)['status'] == 'ok';
    } catch (_) {
      return false;
    }
  }

  /// The crops the server's model knows (ids like 'rice'), so the app never offers a crop it cannot answer.
  Future<List<String>> crops() async {
    final r = await _c.get(_u('/api/v1/meta')).timeout(timeout);
    return [for (final c in _json(r)['crops'] as List) (c as Map)['id'].toString()];
  }

  /// [clientId] (32 hex) makes a resend safe: the server answers a repeat with the same case, not a second copy.
  /// Without it, a send given up on here that still reached the server leaves a copy no one has the key to.
  /// Past [limit] the send is aborted, not just no longer waited for, so a slow link stops uploading too.
  /// The Android client only listens for the abort once connected: the timeout below bounds a connection or
  /// TLS handshake that stalls, and the abort then stops the request the moment it connects.
  Future<ServerAnswer> diagnose(List<Uint8List> photos,
      {String? crop, String lang = 'bn', String? district, String? clientId, Duration limit = timeout}) async {
    final abort = Completer<void>();
    final timer = Timer(limit, abort.complete);
    final req = http.AbortableMultipartRequest('POST', _u('/api/v1/diagnose'), abortTrigger: abort.future)
      ..fields['lang'] = lang;
    if (crop != null) req.fields['crop'] = crop;
    if (clientId != null) req.fields['client_id'] = clientId;
    // the server takes at most 40 characters (main.py, Form(max_length=40), counted in code points like runes)
    // and refuses the whole photo otherwise. Names are "place, district" (weather.dart searchPlaces): when one is
    // too long, e.g. "Shah Amanat International Airport, Chittagong District", keep the district the expert needs.
    // Cut here, where every call passes.
    if (district != null && district.isNotEmpty) {
      final d = district.runes.length > 40 ? district.split(',').last.trim() : district;
      req.fields['district'] = String.fromCharCodes(d.runes.take(40));
    }
    for (var i = 0; i < photos.length; i++) {
      req.files.add(http.MultipartFile.fromBytes('image', photos[i], filename: 'leaf$i.jpg'));
    }
    final http.Response r;
    try {
      r = await _c.send(req).then(http.Response.fromStream).timeout(limit);
    } finally {
      timer.cancel();
    }
    final j = _json(r);
    return ServerAnswer(
      j['case_id'] as String,
      j['access_key'] as String,
      verdictFromWire(j['verdict'] as String),
      [for (final t in j['top'] as List) Candidate.fromJson((t as Map).cast<String, dynamic>())],
      (j['advice'] as Map?)?.cast<String, dynamic>(),
      (j['message'] ?? '') as String,
      (j['model_version'] ?? '') as String,
    );
  }

  Future<void> ask(String caseId, String key, String body) async =>
      _json(await _c.post(_u('/api/v1/cases/$caseId/messages'),
          headers: {'X-Case-Key': key, 'Content-Type': 'application/json'},
          body: jsonEncode({'body': body})).timeout(timeout));

  Future<List<Message>> thread(String caseId, String key) async {
    final r = await _c.get(_u('/api/v1/cases/$caseId/messages'), headers: {'X-Case-Key': key}).timeout(timeout);
    return [for (final m in _jsonList(r)) Message.fromJson((m as Map).cast<String, dynamic>())];
  }

  Future<void> feedback(String caseId, String key, {required bool correct, String? trueLabel}) async =>
      _json(await _c.post(_u('/api/v1/cases/$caseId/feedback'),
          headers: {'X-Case-Key': key, 'Content-Type': 'application/json'},
          body: jsonEncode({'correct': correct, 'true_label': trueLabel})).timeout(timeout));

  Future<void> delete(String caseId, String key) async =>
      _json(await _c.delete(_u('/api/v1/cases/$caseId'), headers: {'X-Case-Key': key}).timeout(timeout));

  /// A check deleted on the phone whose answer never came back, so the phone has no key: its [clientId] finds the
  /// copy if the upload arrived, and the server refuses (410) an upload of it still on its way.
  Future<void> forget(String clientId) async =>
      _json(await _c.delete(_u('/api/v1/cases/by-client/$clientId')).timeout(timeout));

  Map<String, dynamic> _json(http.Response r) {
    final body = utf8.decode(r.bodyBytes);
    if (r.statusCode >= 400) {
      String detail = body;
      try {
        detail = ((jsonDecode(body) as Map)['detail'] ?? body).toString();
      } catch (_) {}
      throw ApiException(r.statusCode, detail);
    }
    return (jsonDecode(body) as Map).cast<String, dynamic>();
  }

  List<dynamic> _jsonList(http.Response r) {
    if (r.statusCode >= 400) throw ApiException(r.statusCode, utf8.decode(r.bodyBytes));
    return jsonDecode(utf8.decode(r.bodyBytes)) as List;
  }
}
