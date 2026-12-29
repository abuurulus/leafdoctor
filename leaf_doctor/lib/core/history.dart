/// Past diagnoses and photos waiting for a signal, kept on the phone (no account needed).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'history_store.dart' if (dart.library.js_interop) 'history_store_web.dart';
import 'verdict.dart';

class Record {
  final String id; // server case id, or 'local-<32 hex>' for an offline answer (older ones: 'local-<ms>')
  final String? accessKey;
  final String? crop;
  final Verdict verdict;
  final List<Candidate> top;
  final DateTime at;
  final bool offline; // answered by the phone's own model
  final List<String> photoPaths;
  final bool pendingUpload; // offline answer that should be re-checked by the server

  Record({required this.id, this.accessKey, this.crop, required this.verdict, required this.top,
      required this.at, required this.offline, required this.photoPaths, this.pendingUpload = false});

  Record copyWith({String? id, String? accessKey, Verdict? verdict, List<Candidate>? top, bool? offline, bool? pendingUpload}) =>
      Record(id: id ?? this.id, accessKey: accessKey ?? this.accessKey, crop: crop, verdict: verdict ?? this.verdict,
          top: top ?? this.top, at: at, offline: offline ?? this.offline, photoPaths: photoPaths,
          pendingUpload: pendingUpload ?? this.pendingUpload);

  Map<String, dynamic> toJson() => {
        'id': id, 'key': accessKey, 'crop': crop, 'verdict': verdict.name, 'top': [for (final t in top) t.toJson()],
        'at': at.toIso8601String(), 'offline': offline, 'photos': photoPaths, 'pending': pendingUpload,
      };

  factory Record.fromJson(Map<String, dynamic> j) => Record(
        id: j['id'] as String,
        accessKey: j['key'] as String?,
        crop: j['crop'] as String?,
        verdict: Verdict.values.byName(j['verdict'] as String),
        top: [for (final t in j['top'] as List) Candidate.fromJson((t as Map).cast<String, dynamic>())],
        at: DateTime.parse(j['at'] as String),
        offline: j['offline'] as bool? ?? false,
        photoPaths: [for (final p in (j['photos'] as List? ?? const [])) p as String],
        pendingUpload: j['pending'] as bool? ?? false,
      );
}

class History {
  History({String? dirPath}) : _store = HistoryStore(dirPath);
  final HistoryStore _store;
  final List<Record> items = [];

  Future<void> load() async {
    items.clear();
    final raw = await _store.readIndex();
    if (raw != null) {
      try {
        items.addAll([for (final j in jsonDecode(raw) as List) Record.fromJson((j as Map).cast())]);
      } catch (_) {
        items.clear();
        await _store.keepBadIndex(raw); // the next save would overwrite it: keep it for recovery
      }
    }
  }

  Future<void> _saving = Future.value();

  /// One write at a time, in call order: two overlapping writes of one file can leave it cut or mixed, and a
  /// History that cannot be read starts empty, losing every check's key. Each write saves the list as it was
  /// when called; the last one holds every change.
  Future<void> _save() {
    final json = jsonEncode([for (final r in items) r.toJson()]);
    final f = _saving.then((_) => _store.writeIndex(json));
    _saving = f.catchError((_) {}); // a failed write must not stop the later ones
    return f;
  }

  Future<String> keepPhoto(List<int> bytes) => _store.savePhoto(bytes);

  /// The photo kept with a record; null once it is gone (deleted, or a web visit that ended).
  Future<Uint8List?> readPhoto(String path) => _store.readPhoto(path);

  // ponytail: no cap on History: every check keeps its key, the only way to delete its server copy. Add a cap
  // on old photos (not rows) if phone storage ever becomes a problem.
  Future<void> add(Record r) async {
    items.insert(0, r);
    await _save();
  }

  Record? byId(String id) => items.where((x) => x.id == id).firstOrNull;

  /// False when [oldId] is gone (deleted meanwhile).
  Future<bool> replace(String oldId, Record r) async {
    final i = items.indexWhere((x) => x.id == oldId);
    if (i < 0) return false;
    items[i] = r;
    await _save();
    return true;
  }

  Future<void> remove(String id) async {
    final i = items.indexWhere((x) => x.id == id);
    if (i < 0) return;
    final r = items.removeAt(i); // out first: the list may change while the photos are deleted
    await _save();
    for (final p in r.photoPaths) {
      await _store.deletePhoto(p);
    }
  }

  List<Record> get pending => items.where((r) => r.pendingUpload).toList();
}
