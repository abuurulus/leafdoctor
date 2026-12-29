/// The web build has no on-device model (TFLite needs native code); the browser always asks the server.
/// Same API as offline_model.dart so the rest of the app does not care which one it got.
library;

import 'dart:typed_data';

import 'lesions.dart';
import 'model_config.dart';

export 'lesions.dart' show Lesion, onFront;
export 'model_config.dart';

class OfflineModel {
  List<String> labels = const [];
  ModelConfig config = const ModelConfig(300, 0.70, 0.30, 'web', {});

  bool get ready => false;

  Future<bool> load() async => false;

  Future<List<double>> probabilities(Uint8List photo) => throw UnsupportedError('no on-device model on the web');

  Future<Float32List?> leafMap(Uint8List photo) async => null;

  void close() {}
}

class RiceModel extends OfflineModel {}

class LesionFinder {
  bool get ready => false;
  Future<void> load() async {}
  Future<(double, List<Lesion>)> find(Uint8List photo) async => (1.0, const <Lesion>[]);
}
