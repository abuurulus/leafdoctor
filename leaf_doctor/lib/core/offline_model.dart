/// The on-phone copy of the model, used when there is no signal.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show AssetManifest, rootBundle;
import 'package:flutter_litert/flutter_litert.dart';

import 'lesions.dart';
import 'model_config.dart';
import 'preprocess.dart';
import 'vein.dart' show leafMapSide;

export 'lesions.dart' show Lesion, onFront;
export 'model_config.dart';

/// Opens a model with the fast CPU kernels (XNNPACK: 239 ms instead of 1395 ms for the rice model on the test device, same
/// probabilities; fp16 weights still run in fp32, like the parity check). Without them the default kernels answer.
Future<Interpreter> openModel(String asset) async {
  try {
    final fast = XNNPackDelegate(options: XNNPackDelegateOptions(numThreads: 4));
    return await Interpreter.fromAsset(asset, options: InterpreterOptions()..threads = 4..addDelegate(fast));
  } catch (e) {
    debugPrint('fast CPU kernels unavailable: $e');
    return Interpreter.fromAsset(asset, options: InterpreterOptions()..threads = 4);
  }
}

class OfflineModel {
  OfflineModel([this.dir = 'assets/model']);
  final String dir;
  Interpreter? _interpreter;
  IsolateInterpreter? _isolate;
  late List<String> labels;
  late ModelConfig config;
  bool _nhwc = true;

  bool get ready => _isolate != null;

  /// Returns false (and stays unavailable) when the model files were not copied into assets.
  Future<bool> load() async {
    try {
      // no model copied in (web build, tests, before install_bundle): skip without a failed asset load,
      // which Flutter reports as an error even when it is caught
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      if (!manifest.listAssets().contains('$dir/app_config.json')) return false;
      config = ModelConfig.fromJson(
          jsonDecode(await rootBundle.loadString('$dir/app_config.json')) as Map<String, dynamic>);
      // install_bundle.py copies the phone file only if it passed parity; without it: online only
      final model = '$dir/${config.tfliteFile}';
      if (!manifest.listAssets().contains(model)) return false;
      labels = (await rootBundle.loadString('$dir/labels.txt'))
          .split('\n')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      _interpreter = await openModel(model);
      final shape = _interpreter!.getInputTensor(0).shape;
      _nhwc = shape.last == 3;
      _isolate = await IsolateInterpreter.create(address: _interpreter!.address);
      return true;
    } catch (e) {
      debugPrint('offline model unavailable: $e');
      return false;
    }
  }

  /// Where is the leaf in front? Only the rice model knows.
  Future<Float32List?> leafMap(Uint8List photo) async => null;

  Future<List<double>> probabilities(Uint8List photo) async {
    final size = config.inputSize;
    final nhwc = await compute(_prep, (photo, size));
    final input = _nhwc ? nhwc : _toNchw(nhwc, size);
    final output = [List<double>.filled(labels.length, 0)];
    await _isolate!.run(input.buffer, output); // raw bytes: no 270,000-element nested list
    return output.first;
  }

  static Float32List _prep((Uint8List, int) a) => preprocessNhwc(a.$1, a.$2);

  static Float32List _toNchw(Float32List x, int s) {
    final out = Float32List(x.length);
    for (var y = 0; y < s; y++) {
      for (var xx = 0; xx < s; xx++) {
        for (var c = 0; c < 3; c++) {
          out[c * s * s + y * s + xx] = x[(y * s + xx) * 3 + c];
        }
      }
    }
    return out;
  }

  void close() {
    _isolate?.close();
    _interpreter?.close();
  }
}

/// RiceVeinNet (thesis/code/export.py): rice only, always on the phone. It sees the whole photo and the leaf in front,
/// turned upright along its veins.
class RiceModel extends OfflineModel {
  RiceModel() : super('assets/rice');
  Interpreter? _finder; // which leaf is in front? (thesis/code/leaf.py)

  @override
  Future<bool> load() async {
    if (!await super.load()) return false;
    try {
      _finder = await openModel('$dir/finder.tflite');
      return true;
    } catch (e) {
      debugPrint('leaf finder unavailable: $e');
      close();
      return false;
    }
  }

  @override
  bool get ready => super.ready && _finder != null;

  /// 80 x 80 numbers from 0 to 1: how sure the finder is that the leaf in front covers this place.
  @override
  Future<Float32List> leafMap(Uint8List photo) async {
    final output = [[for (var i = 0; i < leafMapSide; i++) List<double>.filled(leafMapSide, 0)]];
    _finder!.run((await compute(finderInputOf, photo)).buffer, output); // about 0.8 GFLOP: no isolate needed
    return Float32List.fromList([for (final row in output.first) for (final v in row) 1 / (1 + math.exp(-v))]);
  }

  @override
  Future<List<double>> probabilities(Uint8List photo) async {
    final inputs = _interpreter!.getInputTensors(), side = inputs.firstWhere((t) => t.shape.length == 4 && t.shape[1] == t.shape[2]).shape[1];
    final v = await compute(riceViewsOf, (photo, side, await leafMap(photo)));
    final output = [List<double>.filled(labels.length, 0)];
    await _isolate!.runForMultipleInputs([
      for (final t in inputs) // the converter orders the inputs its own way: match by shape
        (t.shape.length == 2 ? v.gate : Float32List.fromList([for (final b in t.shape[1] == 512 ? v.blade : v.whole) b.toDouble()])).buffer,
    ], {0: output});
    return output.first;
  }
}

/// YOLOv8-Nano: the boxes around the damaged spots of a rice leaf (thesis/code/export_det.py).
class LesionFinder {
  Interpreter? _interpreter; // kept, so that it is not freed while the isolate uses it
  IsolateInterpreter? _isolate;
  bool get ready => _isolate != null;

  Future<void> load() async {
    const file = 'assets/rice/lesions.tflite';
    try {
      if (!(await AssetManifest.loadFromAssetBundle(rootBundle)).listAssets().contains(file)) return;
      _interpreter = await openModel(file);
      _isolate = await IsolateInterpreter.create(address: _interpreter!.address);
    } catch (e) {
      debugPrint('lesion detector unavailable: $e');
    }
  }

  /// Width divided by height of the photo, and the boxes.
  Future<(double, List<Lesion>)> find(Uint8List photo) async {
    final (input, w, h) = await compute(lesionInputOf, photo);
    final output = [[for (var i = 0; i < 9; i++) List<double>.filled(3549, 0)]]; // 4 box values + 5 classes, 3549 anchors
    await _isolate!.run(input.buffer, output);
    return (w / h, lesionsFrom(output.first, w, h));
  }
}
