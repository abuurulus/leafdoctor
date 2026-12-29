/// Phone storage for history: a JSON index and the photos, in the app's documents folder.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

class HistoryStore {
  HistoryStore(this.dirPath);
  final String? dirPath; // tests pass a temp folder

  Future<Directory> _dir() async {
    final d = Directory(dirPath ?? '${(await getApplicationDocumentsDirectory()).path}/leafdoctor');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<File> get _index async => File('${(await _dir()).path}/history.json');

  Future<String?> readIndex() async {
    final f = await _index;
    return await f.exists() ? f.readAsString() : null;
  }

  /// Written beside the index, then renamed over it: a crash mid-write leaves the old index whole.
  Future<void> writeIndex(String json) async {
    final f = await _index;
    await (await File('${f.path}.tmp').writeAsString(json, flush: true)).rename(f.path);
  }

  Future<void> keepBadIndex(String raw) async =>
      File('${(await _dir()).path}/history.bad-${DateTime.now().millisecondsSinceEpoch}.json').writeAsString(raw);

  Future<String> savePhoto(List<int> bytes) async {
    final f = File('${(await _dir()).path}/p${DateTime.now().microsecondsSinceEpoch}.jpg');
    await f.writeAsBytes(bytes);
    return f.path;
  }

  Future<Uint8List?> readPhoto(String path) async {
    final f = File(path);
    return await f.exists() ? f.readAsBytes() : null;
  }

  Future<void> deletePhoto(String path) async {
    final f = File(path);
    if (await f.exists()) await f.delete();
  }
}
