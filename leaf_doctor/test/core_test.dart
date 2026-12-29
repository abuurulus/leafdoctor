import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:leaf_doctor/core/api.dart';
import 'package:leaf_doctor/core/app_state.dart';
import 'package:leaf_doctor/core/history.dart';
import 'package:leaf_doctor/core/knowledge.dart';
import 'package:leaf_doctor/core/l10n.dart';
import 'package:leaf_doctor/core/offline_model.dart';
import 'package:leaf_doctor/core/preprocess.dart';
import 'package:leaf_doctor/core/verdict.dart';
import 'package:leaf_doctor/core/weather.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'weather_test.dart' show forecastJson;

class _ServerKnows extends LeafApi {
  _ServerKnows(this.known) : super('http://test');
  final List<String> known;
  final sentCrops = <String?>[];
  final clientIds = <String?>[];
  final deleted = <String>[];
  Completer<void>? gate; // when set, an upload waits for it
  Object? failUpload; // when set, the next upload throws it (e.g. a timeout on a slow link)
  int deleteStatus = 200;
  Object? failDelete; // when set, a delete throws it (e.g. no network)
  final refuseDelete = <String>{}; // case ids the server refuses to delete (500)
  Completer<void>? deleteGate; // when set, a delete waits for it
  var deleteTries = 0;
  final forgotten = <String>[]; // client ids deleted by id (api.forget); an upload of one is refused (410)
  Object? failForget;
  @override
  Future<bool> reachable() async => true;
  @override
  Future<List<String>> crops() async => known;
  @override
  Future<ServerAnswer> diagnose(List<Uint8List> photos,
      {String? crop, String lang = 'bn', String? district, String? clientId, Duration limit = LeafApi.timeout}) async {
    sentCrops.add(crop);
    clientIds.add(clientId);
    final n = sentCrops.length;
    final f = failUpload;
    failUpload = null;
    if (f != null) throw f;
    await gate?.future;
    if (forgotten.contains(clientId)) throw ApiException(410, 'this check was deleted on the phone');
    return ServerAnswer('c$n', 'k', Verdict.notSure, const [Candidate('rice__blast', 0.4)], null, '', 'test');
  }
  @override
  Future<void> delete(String caseId, String key) async {
    deleteTries++;
    await deleteGate?.future;
    if (failDelete != null) throw failDelete!;
    if (deleteStatus != 200) throw ApiException(deleteStatus, 'refused');
    if (refuseDelete.contains(caseId)) throw ApiException(500, 'refused');
    deleted.add(caseId);
  }
  @override
  Future<void> forget(String clientId) async {
    if (failForget != null) throw failForget!;
    forgotten.add(clientId);
  }
}

class _MetaFailsLater extends _ServerKnows {
  _MetaFailsLater() : super(const ['rice']);
  var calls = 0;
  @override
  Future<List<String>> crops() async => calls++ == 0 ? known : throw ApiException(500, 'meta down');
}

/// The phone's own model, answering "rice blast" for anything.
class _PhoneModel extends OfflineModel {
  @override
  Future<bool> load() async {
    this.labels = ['rice__blast', 'rice__healthy']; // this.: the file's own `labels` would win otherwise
    config = const ModelConfig(300, 0.5, 0.5, 'test', {});
    return true;
  }

  @override
  Future<List<double>> probabilities(Uint8List photo) async => [0.9, 0.1];
}

/// The rice model, loaded: answers "tungro" for anything.
class _RiceReady extends _PhoneModel {
  @override
  bool get ready => true;
  @override
  Future<bool> load() async {
    await super.load();
    this.labels = ['rice__tungro', 'rice__healthy'];
    return true;
  }
}

/// No model on the phone, like the web app: no answer at all without the server.
class _NoModel extends OfflineModel {
  @override
  Future<bool> load() async => false;
}

/// The real HTTP client, whatever the test binding would put in its place.
class _RealHttp extends HttpOverrides {}

Future<String> _pendingCheck(History h, String id) async {
  final photo = await h.keepPhoto(img.encodeJpg(img.Image(width: 16, height: 16)));
  await h.add(Record(id: id, crop: 'rice', verdict: Verdict.notSure, top: const [], at: DateTime(2026, 12, 13),
      offline: true, photoPaths: [photo], pendingUpload: true));
  return id;
}

class _MetaFails extends _ServerKnows {
  _MetaFails() : super(const []);
  @override
  Future<List<String>> crops() async => throw ApiException(500, 'meta down');
}

const labels = ['cotton__bacterial_blight', 'cotton__healthy_leaf', 'rice__blast', 'rice__healthy'];

void main() {
  group('decide() - same cases as server/tests/test_api.py', () {
    test('clear disease', () {
      final d = decide(labels, [0.02, 0.03, 0.9, 0.05], rejectBelow: 0.7);
      expect(d.verdict, Verdict.disease);
      expect(d.top.first.label, 'rice__blast');
    });
    test('healthy is never reported as a disease', () {
      expect(decide(labels, [0.02, 0.03, 0.05, 0.9], rejectBelow: 0.7).verdict, Verdict.healthy);
    });
    test('low confidence says not sure', () {
      expect(decide(labels, [0.25, 0.25, 0.3, 0.2], rejectBelow: 0.7).verdict, Verdict.notSure);
    });
    test('crop filter renormalises inside the crop', () {
      final d = decide(labels, [0.1, 0.1, 0.6, 0.2], rejectBelow: 0.7, crop: 'rice');
      expect(d.top.every((c) => c.label.startsWith('rice__')), isTrue);
      expect(d.top.first.confidence, closeTo(0.75, 1e-9));
      expect(d.verdict, Verdict.disease);
    });
    test('photo of another crop is wrong_crop', () {
      final d = decide(labels, [0.05, 0.05, 0.8, 0.1], rejectBelow: 0.7, crop: 'cotton');
      expect(d.verdict, Verdict.wrongCrop);
      expect(d.cropMass, closeTo(0.10, 1e-9));
    });
    test('between the two limits a disease is probable, but never health', () {
      Verdict ask(List<double> p, {Map<String, double> likelyByCrop = const {}, Map<String, double> rejectByCrop = const {}}) =>
          decide(const ['rice__brown_spot', 'rice__healthy', 'mango__healthy'], p, rejectBelow: 0.78, likelyFrom: 0.5,
              likelyByCrop: likelyByCrop, rejectByCrop: rejectByCrop).verdict;
      expect([ask([0.8, 0.1, 0.1]), ask([0.6, 0.3, 0.1]), ask([0.45, 0.35, 0.2])], [Verdict.disease, Verdict.likely, Verdict.notSure]);
      expect(ask([0.3, 0.6, 0.1]), Verdict.notSure); // "probably healthy" is never said
      expect(ask([0.6, 0.3, 0.1], likelyByCrop: {'rice': 0.7}), Verdict.notSure); // a crop has its own limit
      expect(ask([0.1, 0.3, 0.6], rejectByCrop: {'mango__healthy': 0.6}), Verdict.healthy); // and so has one class
      expect(decide(labels, [0.1, 0.1, 0.6, 0.2], rejectBelow: 0.7).verdict, Verdict.notSure); // old config file: as before
      expect(decide(const ['rice__brown_spot', 'rice__healthy'], [0.78302, 0.21698], rejectBelow: 0.7830172).verdict, Verdict.disease); // same case as in server/tests
    });
    test('the installed model files carry both limits', () {
      ModelConfig read(String f) => ModelConfig.fromJson(jsonDecode(File(f).readAsStringSync()) as Map<String, dynamic>);
      final rice = read('assets/rice/app_config.json'), other = read('assets/model/app_config.json');
      expect(rice.likelyFrom, 0.5);
      expect(rice.rejectBelow, greaterThan(rice.likelyFrom));
      expect(other.likelyFrom, double.infinity); // only the crops that earned it say "probably"
      expect(other.likelyByCrop['bean'], 0.7);
    });
    test('averaging several photos', () {
      expect(averageProbs([[1, 0], [0, 1]]), [0.5, 0.5]);
    });
  });

  group('preprocess', () {
    Uint8List jpegWithOrientation() {
      final im = img.Image(width: 40, height: 20);
      img.fill(im, color: img.ColorRgb8(255, 0, 0));
      img.fillRect(im, x1: 20, y1: 0, x2: 39, y2: 19, color: img.ColorRgb8(0, 0, 255)); // left red, right blue
      im.exif.imageIfd.orientation = 6; // "rotate 90 clockwise to view"
      return img.encodeJpg(im, quality: 95);
    }

    test('EXIF rotation is applied before resizing (matches the server test)', () {
      final x = preprocessNhwc(jpegWithOrientation(), 30);
      expect(x.length, 30 * 30 * 3);
      double px(int row, int col, int ch) => x[(row * 30 + col) * 3 + ch];
      expect(px(2, 15, 0), greaterThan(200)); // red on top
      expect(px(27, 15, 2), greaterThan(200)); // blue at the bottom
    });

    test('values stay raw 0..255 (the model normalises)', () {
      final x = preprocessNhwc(jpegWithOrientation(), 16);
      expect(x.reduce((a, b) => a > b ? a : b), lessThanOrEqualTo(255));
      expect(x.reduce((a, b) => a > b ? a : b), greaterThan(200));
    });

    test('upload copy is small and carries no EXIF', () {
      final big = img.Image(width: 3000, height: 2000);
      big.exif.gpsIfd['GPSLatitude'] = img.IfdValueRational(23, 1);
      final out = shrinkForUpload(img.encodeJpg(big));
      final back = img.decodeJpg(out)!;
      expect(back.width, 1024);
      expect(back.exif.gpsIfd.isEmpty, isTrue);
    });

    test('not an image throws a FormatException', () {
      expect(() => preprocessNhwc(Uint8List.fromList([1, 2, 3]), 30), throwsFormatException);
    });
  });

  test('Bangla digits', () {
    expect(digits('16123', 'bn'), '১৬১২৩');
    expect(pct(0.834, 'bn'), '৮৩%');
    expect(pct(0.9996, 'en'), '99%'); // never 100%
    expect(digits('16123', 'en'), '16123');
  });

  test('shared advice reaches every crop; the bundled file is the server file', () {
    final file = File('assets/knowledge/diseases.json').readAsStringSync();
    // the server keeps the same file; this project now lives apart from it, so compare only when it is there
    final server = File('../server/knowledge/diseases.json');
    if (server.existsSync()) expect(file, server.readAsStringSync());
    final j = jsonDecode(file) as Map<String, dynamic>;
    final d = j['diseases'] as Map<String, dynamic>;
    final k = Knowledge()..loadFrom(j);
    // tomato and papaya have no dry_leaf entry of their own, so both use '*__dry_leaf'
    expect(k.advice('tomato__dry_leaf', 'bn')!.steps, k.advice('papaya__dry_leaf', 'bn')!.steps);
    expect(k.name('tomato__dry_leaf', 'en'), (d['*__dry_leaf'] as Map)['name_en']);
    // an exact entry beats the shared one
    expect(k.name('zucchini__downy_mildew', 'en'), (d['zucchini__downy_mildew'] as Map)['name_en']);
    expect(k.name('zucchini__downy_mildew', 'en'), isNot((d['*__downy_mildew'] as Map)['name_en']));
    expect(k.advice('rice__healthy', 'bn'), isNull);
    expect(k.name('rice__healthy', 'bn'), 'সুস্থ পাতা');
    // the library lists only a crop's own entries, never the shared '*__' ones
    expect(k.diseasesOf('rice', 'bn'), everyElement(startsWith('rice__')));
    expect(k.diseasesOf('rice', 'bn').length, 15);   // + leaf smut (run 5)
  });

  test('crop tiles follow the model that answers, not the fixed list', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final s = AppState(apiFactory: (_) => _ServerKnows(['tomato', 'rice']), history: History(dirPath: dir.path));
    await s.init();
    s.knowledge.loadFrom({'crops': {'rice': {'bn': 'ধান'}, 'tomato': {'bn': 'টমেটো'}, 'agrivision4': {'bn': 'অন্যান্য সবজি'}}});
    expect(s.crops, ['rice', 'tomato']); // knowledge-file order, and no 'other vegetables' tile
    await dir.delete(recursive: true);
  });

  test('a crop the server does not know goes as "crop not named", not as a refused photo', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final api = _ServerKnows(['rice']);
    final s = AppState(apiFactory: (_) => api, history: History(dirPath: dir.path));
    await s.init(); // online: the server's crop list is known
    final jpg = img.encodeJpg(img.Image(width: 16, height: 16));
    await s.diagnose([jpg], 'agrivision4'); // "other vegetables", saved before the list arrived: 422 on the server
    await s.diagnose([jpg], 'rice');
    await s.diagnose([jpg], null);
    expect(api.sentCrops, [null, 'rice', null]);
    await dir.delete(recursive: true);
  });

  test('a long area name keeps its district, within the 40 characters the server accepts', () async {
    final bodies = <String>[];
    final api = LeafApi('http://test', client: MockClient((req) async {
      bodies.add(utf8.decode(req.bodyBytes));
      return http.Response(jsonEncode({'case_id': 'c', 'access_key': 'k', 'verdict': 'not_sure', 'top': []}), 200);
    }));
    // a real geocoder answer (54 characters), and a Bangla one of 60 code points; main.py: max_length=40
    await api.diagnose([Uint8List(3)], district: 'Shah Amanat International Airport, Chittagong District');
    await api.diagnose([Uint8List(3)], district: 'চট্টগ্রাম ' * 6);
    await api.diagnose([Uint8List(3)], district: 'Gazipur');
    expect(bodies[0], contains('\r\n\r\nChittagong District\r\n')); // the part the expert needs
    expect(bodies[1], contains('\r\n\r\n${'চট্টগ্রাম ' * 4}\r\n'));
    expect(bodies[2], contains('\r\n\r\nGazipur\r\n'));
  });

  test('without the server\'s crop list the app is not online, so no crop can be refused', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final s = AppState(apiFactory: (_) => _MetaFails(), history: History(dirPath: dir.path));
    await s.init();
    expect(s.online, isFalse);
    await dir.delete(recursive: true);
  });

  test('an offline check sent later also goes without a crop the server does not know', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final h = History(dirPath: dir.path);
    final photo = await h.keepPhoto(img.encodeJpg(img.Image(width: 16, height: 16)));
    await h.add(Record(id: 'local-1', crop: 'agrivision4', verdict: Verdict.notSure, top: const [],
        at: DateTime(2026, 12, 13), offline: true, photoPaths: [photo], pendingUpload: true));
    final api = _ServerKnows(['rice']);
    final s = AppState(apiFactory: (_) => api, history: History(dirPath: dir.path));
    await s.init(); // online: the pending check is sent
    await s.syncPending(); // the run init started (not waited for there, so pull-to-refresh does not spin)
    expect(api.sentCrops, [null]);
    expect(s.history.pending, isEmpty);
    await dir.delete(recursive: true);
  });

  test('a crop list that fails later keeps the last one, so the app stays online', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final api = _MetaFailsLater(); // one instance: the app makes a new LeafApi per call
    final s = AppState(apiFactory: (_) => api, history: History(dirPath: dir.path));
    await s.init();
    expect(s.online, isTrue);
    await s.refreshConnection(); // /meta fails now
    expect(s.online, isTrue);
    await dir.delete(recursive: true);
  });

  test('two syncs at once upload each offline check once', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final h = History(dirPath: dir.path);
    await _pendingCheck(h, 'local-1');
    await _pendingCheck(h, 'local-2');
    final api = _ServerKnows(['rice']);
    final s = AppState(apiFactory: (_) => api, history: h);
    await Future.wait([s.syncPending(), s.syncPending()]); // e.g. app start and a pull-to-refresh
    expect(api.sentCrops.length, 2);
    expect(api.clientIds, [null, null]); // 'local-<ms>' ids are guessable: they go without one
    expect(h.pending, isEmpty);
    await dir.delete(recursive: true);
  });

  test('a check swiped away while it uploads takes its new server copy with it', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final h = History(dirPath: dir.path);
    await _pendingCheck(h, 'local-1');
    final api = _ServerKnows(['rice'])..gate = Completer<void>();
    final s = AppState(apiFactory: (_) => api, history: h);
    final sync = s.syncPending();
    while (api.sentCrops.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5)); // until the upload is on its way
    }
    await h.remove('local-1');
    api.gate!.complete();
    await sync;
    expect(api.deleted, ['c1']);
    expect(h.items, isEmpty);
    await dir.delete(recursive: true);
  });

  test('a check leaves History only once its server copy is gone, and the farmer is told why not', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final api = _ServerKnows(['rice']);
    final s = AppState(apiFactory: (_) => api, history: History(dirPath: dir.path));
    Record check(String id, String? key) => Record(id: id, accessKey: key, crop: 'rice', verdict: Verdict.notSure,
        top: const [], at: DateTime(2026, 12, 13), offline: false, photoPaths: const []);
    expect(await s.deleteServerCopy(check('local-1', null)), isNull); // never sent
    api.failDelete = http.ClientException('no network');
    expect(await s.deleteServerCopy(check('c1', 'k')), 'delete_offline'); // keep it: its key is still needed
    api.failDelete = TimeoutException('a free server waking up');
    expect(await s.deleteServerCopy(check('c1', 'k')), 'delete_busy');
    api.failDelete = null;
    expect(s.online, isFalse); // never checked: a stale "offline" must not stop the request
    expect(await s.deleteServerCopy(check('c1', 'k')), isNull);
    expect(api.deleted, ['c1']);
    api.deleteStatus = 404; // already gone: a redeploy wipes the server's disk
    expect(await s.deleteServerCopy(check('c2', 'k')), isNull);
    api.deleteStatus = 500;
    expect(await s.deleteServerCopy(check('c3', 'k')), 'delete_busy');
    await dir.delete(recursive: true);
  });

  test('a check whose upload timed out goes again with the same id, so the server keeps one copy', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final api = _ServerKnows(['rice'])..failUpload = TimeoutException('slow link'); // it may still have arrived
    final s = AppState(apiFactory: (_) => api, history: History(dirPath: dir.path), model: _PhoneModel());
    await s.init();
    final o = await s.diagnose([img.encodeJpg(img.Image(width: 16, height: 16))], 'rice');
    expect((o.record.offline, o.record.pendingUpload), (true, true)); // the phone answered
    await s.syncPending();
    expect(api.clientIds, hasLength(2));
    expect(api.clientIds.first, matches(RegExp(r'^[0-9a-f]{32}$'))); // 128 random bits: the key to a case
    expect(api.clientIds.last, api.clientIds.first);
    expect(s.history.items.single.id, 'c2');
    await dir.delete(recursive: true);
  });

  test('each check a sync sends shows at once, so a swipe never meets a row without its key', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final h = History(dirPath: dir.path);
    await _pendingCheck(h, 'local-2');
    await _pendingCheck(h, 'local-1'); // newest first: sent first
    final api = _ServerKnows(['rice']);
    final s = AppState(apiFactory: (_) => api, history: h);
    final seen = <String>[];
    s.addListener(() => seen.add(h.items.map((r) => r.id).join(',')));
    final first = api.gate = Completer<void>(); // each upload waits for the gate set when it starts
    final sync = s.syncPending();
    while (api.sentCrops.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final second = api.gate = Completer<void>();
    first.complete();
    while (api.sentCrops.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(seen, ['c1,local-2']); // redrawn while local-2 still uploads
    second.complete();
    await sync;
    expect(seen.last, 'c1,c2');
    await dir.delete(recursive: true);
  });

  test('a server copy left by a check swiped away mid-upload is deleted on a later sync', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final h = History(dirPath: dir.path);
    await _pendingCheck(h, 'local-1');
    final api = _ServerKnows(['rice'])..gate = Completer<void>();
    final s = AppState(apiFactory: (_) => api, history: h);
    final sync = s.syncPending();
    while (api.sentCrops.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await h.remove('local-1'); // swiped away meanwhile
    api.failDelete = http.ClientException('signal lost right after the upload');
    api.gate!.complete();
    await sync;
    expect(api.deleted, isEmpty);
    api.failDelete = null;
    await s.syncPending();
    expect(api.deleted, ['c1']); // its id and key were kept for this
    await s.syncPending();
    expect(api.deleted, ['c1']); // and then forgotten
    await dir.delete(recursive: true);
  });

  test('a check whose answer never came back, deleted with no signal, is deleted on the server later by its id', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final api = _ServerKnows(['rice'])..failUpload = TimeoutException('answer lost'); // the copy may have arrived
    final s = AppState(apiFactory: (_) => api, history: History(dirPath: dir.path), model: _PhoneModel());
    await s.init();
    final o = await s.diagnose([img.encodeJpg(img.Image(width: 16, height: 16))], 'rice');
    final id = api.clientIds.single!;
    api.failForget = http.ClientException('no signal');
    expect(await s.deleteServerCopy(o.record), isNull); // no key: the check can go now
    await s.history.remove(o.record.id);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('server_copies_to_delete'), [id]); // its id is all that is left to find the copy by
    api.failForget = null;
    await s.syncPending();
    expect(api.forgotten, [id]);
    expect(prefs.getStringList('server_copies_to_delete'), isEmpty);
    expect(api.clientIds, hasLength(1)); // and it is not sent again
    await dir.delete(recursive: true);
  });

  test('a copy to delete is saved before its delete is tried: closing the app meanwhile cannot lose it', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final h = History(dirPath: dir.path);
    await _pendingCheck(h, 'local-1');
    final api = _ServerKnows(['rice'])
      ..gate = Completer<void>()
      ..deleteGate = Completer<void>();
    final s = AppState(apiFactory: (_) => api, history: h);
    final sync = s.syncPending();
    while (api.sentCrops.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await h.remove('local-1'); // swiped away while it uploads
    api.gate!.complete();
    for (var i = 0; i < 200 && api.deleteTries == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5)); // the delete of its new copy waits on the server
    }
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('server_copies_to_delete'), ['c1 k']);
    api.deleteGate!.complete();
    await sync;
    expect(api.deleted, ['c1']);
    expect(prefs.getStringList('server_copies_to_delete'), isEmpty);
    await dir.delete(recursive: true);
  });

  test('a check deleted just before the app was closed is finished on the next start, and the rest still go', () async {
    final x = 'ab' * 16;
    SharedPreferences.setMockInitialValues({'server_copies_to_delete': [x]}); // saved; its History removal was not
    final dir = await Directory.systemTemp.createTemp('ld');
    final h = History(dirPath: dir.path);
    await _pendingCheck(h, 'local-2');
    await _pendingCheck(h, 'local-$x'); // newest: sent first
    final api = _ServerKnows(['rice']);
    final s = AppState(apiFactory: (_) => api, history: h);
    await s.syncPending();
    expect(api.forgotten, [x]);
    expect(h.items.map((r) => r.id), ['c2']); // the server refused it (410): it goes from History, the next one is sent
    await dir.delete(recursive: true);
  });

  test('a copy kept while a delete run is under way joins that run, and its save keeps the new copy', () async {
    SharedPreferences.setMockInitialValues({'server_copies_to_delete': ['c1 k']});
    final dir = await Directory.systemTemp.createTemp('ld');
    final h = History(dirPath: dir.path);
    final x = 'cd' * 16;
    await _pendingCheck(h, 'local-$x');
    final api = _ServerKnows(['rice'])..deleteGate = Completer<void>();
    final s = AppState(apiFactory: (_) => api, history: h);
    final sync = s.syncPending();
    for (var i = 0; i < 200 && api.deleteTries == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5)); // the run deletes c1, slowly
    }
    expect(await s.deleteServerCopy(h.byId('local-$x')!), isNull); // the farmer deletes a check meanwhile
    await h.remove('local-$x');
    api.deleteGate!.complete();
    await sync;
    expect([api.deleted, api.deleteTries, api.forgotten], [['c1'], 1, [x]]); // one run, each copy sent once
    expect((await SharedPreferences.getInstance()).getStringList('server_copies_to_delete'), isEmpty);
    expect(api.sentCrops, isEmpty); // deleted before its turn to upload
    await dir.delete(recursive: true);
  });

  test('copies kept to delete: a refused one waits for next time, no signal stops the run', () async {
    SharedPreferences.setMockInitialValues({'server_copies_to_delete': ['c1 k', 'c2 k', 'c3 k']});
    final dir = await Directory.systemTemp.createTemp('ld');
    final api = _ServerKnows(['rice'])
      ..refuseDelete.add('c1')
      ..failDelete = TimeoutException('no signal');
    final s = AppState(apiFactory: (_) => api, history: History(dirPath: dir.path));
    await s.syncPending();
    expect(api.deleteTries, 1); // the others would only wait out the same timeout
    api.failDelete = null;
    await s.syncPending();
    expect(api.deleted, ['c2', 'c3']);
    expect((await SharedPreferences.getInstance()).getStringList('server_copies_to_delete'), ['c1 k']);
    api
      ..refuseDelete.clear()
      ..deleteStatus = 404; // its copy already gone (a redeploy wipes the disk): nothing left to retry
    await s.syncPending();
    expect((await SharedPreferences.getInstance()).getStringList('server_copies_to_delete'), isEmpty);
    await dir.delete(recursive: true);
  });

  test('rice goes to the rice model on the phone, online or not, and the server never overrules it', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final api = _ServerKnows(['rice', 'cotton']);
    final s = AppState(apiFactory: (_) => api, history: History(dirPath: dir.path), model: _PhoneModel(), riceModel: _RiceReady());
    await s.init();
    final photo = img.encodeJpg(img.Image(width: 16, height: 16));
    final r = (await s.diagnose([photo], 'rice')).record;
    expect(r.top.first.label, 'rice__tungro');
    expect((r.offline, r.pendingUpload), (true, false));
    await s.syncPending();
    expect(api.clientIds, isEmpty);
    await s.diagnose([photo], 'cotton');
    expect(api.clientIds, hasLength(1)); // any other crop still asks the server
    api.failUpload = TimeoutException('no signal');
    final unnamed = (await s.diagnose([photo], null)).record; // the general model sees rice: the rice model answers
    expect(unnamed.top.first.label, 'rice__tungro');
    await dir.delete(recursive: true);
  });

  test('a check that got no answer at all (no model on the phone: the web app) leaves no copy on the server', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    final api = _ServerKnows(['rice'])..failUpload = TimeoutException('answer lost');
    final s = AppState(apiFactory: (_) => api, history: History(dirPath: dir.path), model: _NoModel());
    await s.init();
    await expectLater(s.diagnose([img.encodeJpg(img.Image(width: 16, height: 16))], 'rice'), throwsStateError);
    for (var i = 0; i < 100 && api.forgotten.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(api.forgotten, [api.clientIds.single]);
    await dir.delete(recursive: true);
  });

  test('a server that takes the connection but never answers is given up on in time', () async {
    final srv = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final held = <Socket>[];
    srv.listen(held.add); // accepts and stays silent: a TLS handshake that never ends, or no answer
    for (final scheme in ['https', 'http']) {
      final api = HttpOverrides.runWithHttpOverrides(() => LeafApi('$scheme://127.0.0.1:${srv.port}'), _RealHttp());
      final sw = Stopwatch()..start();
      await expectLater(
          api.diagnose([Uint8List(8)], limit: const Duration(milliseconds: 300))
              .timeout(const Duration(seconds: 10), onTimeout: () => throw StateError('$scheme: still waiting')),
          throwsA(isNot(isA<StateError>())));
      expect(sw.elapsed, lessThan(const Duration(seconds: 3)), reason: scheme);
    }
    for (final c in held) {
      c.destroy();
    }
    await srv.close();
  });

  test('History saves one change at a time, so a restart reads every change', () async {
    final dir = await Directory.systemTemp.createTemp('ld');
    final h = History(dirPath: dir.path);
    for (var i = 0; i < 60; i++) {
      await h.add(Record(id: 'c$i', accessKey: 'k$i', crop: 'rice', verdict: Verdict.notSure, top: const [],
          at: DateTime(2026, 12, 13), offline: false, photoPaths: const []));
    }
    // e.g. a sync's replace, a swipe's remove and a new check, in the same moment
    await Future.wait([
      h.replace('c5', h.byId('c5')!.copyWith(accessKey: 'a-longer-key-than-before-${'x' * 40}')),
      h.remove('c30'),
      h.add(Record(id: 'new', crop: 'rice', verdict: Verdict.healthy, top: const [], at: DateTime(2026, 12, 13),
          offline: false, photoPaths: const [])),
    ]);
    final again = History(dirPath: dir.path);
    await again.load();
    expect(again.items.length, 60);
    expect(again.byId('c30'), isNull);
    expect(again.byId('c5')!.accessKey, startsWith('a-longer-key'));
    expect(again.items.first.id, 'new');
    await dir.delete(recursive: true);
  });

  test('an unreadable History is kept aside, not overwritten by the next check', () async {
    final dir = await Directory.systemTemp.createTemp('ld');
    File('${dir.path}/history.json').writeAsStringSync('[{"id": "c1", "key": "k1"'); // cut short
    final h = History(dirPath: dir.path);
    await h.load();
    expect(h.items, isEmpty);
    final kept = dir.listSync().whereType<File>().where((f) => f.path.contains('history.bad-')).toList();
    expect(kept.single.readAsStringSync(), '[{"id": "c1", "key": "k1"');
    await dir.delete(recursive: true);
  });

  test('two checks deleted at once: exactly those two go, with their photos', () async {
    final dir = await Directory.systemTemp.createTemp('ld');
    final h = History(dirPath: dir.path);
    final photos = <String, String>{};
    for (final id in ['c', 'b', 'a']) {
      photos[id] = await h.keepPhoto(img.encodeJpg(img.Image(width: 8, height: 8)));
      await h.add(Record(id: id, crop: 'rice', verdict: Verdict.notSure, top: const [], at: DateTime(2026, 12, 13),
          offline: false, photoPaths: [photos[id]!]));
    }
    await Future.wait([h.remove('a'), h.remove('b')]); // two swipes whose deletes answer together
    expect(h.items.map((r) => r.id), ['c']);
    expect([for (final id in ['a', 'b', 'c']) File(photos[id]!).existsSync()], [false, false, true]);
    await Future.wait([h.remove('c'), h.add(Record(id: 'd', crop: 'rice', verdict: Verdict.notSure, top: const [],
        at: DateTime(2026, 12, 13), offline: false, photoPaths: const []))]); // a new check while one is deleted
    expect(h.items.map((r) => r.id), ['d']);
    await dir.delete(recursive: true);
  });

  test('History keeps every check: none drops out with the key to its server copy', () async {
    final dir = await Directory.systemTemp.createTemp('ld');
    final h = History(dirPath: dir.path);
    for (var i = 0; i < 201; i++) {
      await h.add(Record(id: 'c$i', accessKey: 'k$i', crop: 'rice', verdict: Verdict.notSure, top: const [],
          at: DateTime(2026, 12, 13), offline: false, photoPaths: const []));
    }
    expect(h.items.length, 201);
    expect(h.byId('c0')!.accessKey, 'k0');
    await dir.delete(recursive: true);
  });

  test("a forecast that arrives after the farmer picked another area is dropped", () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ld');
    String body(double temp) => jsonEncode(forecastJson()..['current'] = {
          ...(forecastJson()['current'] as Map<String, dynamic>), 'temperature_2m': temp});
    final slow = Completer<String>();
    final s = AppState(history: History(dirPath: dir.path),
        forecast: (p) => p.name == 'Gazipur' ? slow.future : Future.value(body(30)));
    s.place = const Place('Gazipur', 24.0, 90.4);
    final old = s.refreshWeather(); // weak signal: Gazipur's forecast is slow
    await s.setPlace(const Place('Sylhet', 24.9, 91.9)); // Sylhet's comes at once
    slow.complete(body(20)); // then Gazipur's arrives
    await old;
    expect((s.place!.name, s.weather!.temp), ('Sylhet', 30.0));
    await dir.delete(recursive: true);
  });

  test('history survives a restart and deletes photos', () async {
    final dir = await Directory.systemTemp.createTemp('leafdoctor');
    final h = History(dirPath: dir.path);
    final p = await h.keepPhoto([1, 2, 3]);
    await h.add(Record(id: 'local-1', crop: 'rice', verdict: Verdict.disease, top: const [Candidate('rice__blast', 0.9)],
        at: DateTime(2026, 9, 27), offline: true, photoPaths: [p], pendingUpload: true));
    final h2 = History(dirPath: dir.path);
    await h2.load();
    expect(h2.items.single.top.single.label, 'rice__blast');
    expect(h2.pending.length, 1);
    await h2.remove('local-1');
    expect(File(p).existsSync(), isFalse);
    await dir.delete(recursive: true);
  });

  // Written by notebook cell 28.6 into app_bundle.zip/dart_parity; copy to test/fixtures/parity.
  test('Dart preprocessing matches Python on real photos', () {
    final dir = Directory('test/fixtures/parity');
    final man = File('${dir.path}/manifest.json');
    if (!man.existsSync()) {
      markTestSkipped('no parity fixtures yet - run notebook 28.6 and copy dart_parity/ here');
      return;
    }
    final m = jsonDecode(man.readAsStringSync()) as Map<String, dynamic>;
    final size = m['size'] as int;
    for (final s in m['samples'] as List) {
      final dart = preprocessNhwc(File('${dir.path}/${s['image']}').readAsBytesSync(), size);
      final py = File('${dir.path}/${s['tensor']}').readAsBytesSync().buffer.asFloat32List();
      var sum = 0.0;
      for (var i = 0; i < dart.length; i++) {
        sum += (dart[i] - py[i]).abs();
      }
      // box-average vs PIL antialiased bilinear differ slightly; a wrong channel order,
      // missing EXIF rotation or crop would put this far above 10 grey levels
      expect(sum / dart.length, lessThan(6.0), reason: '${s['image']}');
    }
  });
}
