/// Browser storage for history: the index survives in localStorage (via shared_preferences);
/// photos stay in memory for the visit only, because localStorage holds a few MB at most.
library;

import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

class HistoryStore {
  HistoryStore(this.dirPath);
  final String? dirPath; // unused on the web
  static const _key = 'history_v1';
  static final Map<String, Uint8List> _photos = {}; // ponytail: session only, add IndexedDB if users want old photos

  Future<String?> readIndex() async => (await SharedPreferences.getInstance()).getString(_key);

  Future<void> writeIndex(String json) async => (await SharedPreferences.getInstance()).setString(_key, json);

  Future<void> keepBadIndex(String raw) async => (await SharedPreferences.getInstance()).setString('${_key}_bad', raw);

  Future<String> savePhoto(List<int> bytes) async {
    final id = 'mem-${DateTime.now().microsecondsSinceEpoch}';
    _photos[id] = Uint8List.fromList(bytes);
    return id;
  }

  Future<Uint8List?> readPhoto(String id) async => _photos[id];

  Future<void> deletePhoto(String id) async => _photos.remove(id);
}
