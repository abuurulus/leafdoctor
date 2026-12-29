// A stand-alone build (no test tool needed) for a slow emulator or a real phone: do the models answer as on the computer,
// how long does one photo take, and what does the result page of every class look like?
//   flutter build apk --profile -t integration_test/device_app.dart --target-platform android-x64   (android-arm64 for a phone)
//   python thesis/code/shots.py <device>   installs it, serves the photos, reads the log and takes a picture at every line "SHOT <name>"
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_litert/flutter_litert.dart';
import 'package:leaf_doctor/core/app_state.dart';
import 'package:leaf_doctor/core/preprocess.dart';
import 'package:leaf_doctor/core/vein.dart' show leafMapSide;
import 'package:leaf_doctor/main.dart';
import 'package:leaf_doctor/ui/result_page.dart';
import 'package:leaf_doctor/ui/theme.dart';


const host = 'http://127.0.0.1:8765'; // the computer, through "adb reverse"
Future<Uint8List> get(String f) async => consolidateHttpClientResponseBytes(await (await HttpClient().getUrl(Uri.parse('$host/$f'))).close());
void say(String s) => debugPrint(s, wrapWidth: 4000);
int top(List<double> v) => v.indexOf(v.reduce(math.max));
int median(List<int> v) => (v..sort())[v.length ~/ 2];

final page = ValueNotifier<Widget>(const MaterialApp(home: Scaffold(body: Center(child: Text('device test')))));

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final s = AppState();
  runApp(AppScope(state: s, child: ValueListenableBuilder(valueListenable: page, builder: (_, w, _) => w)));
  try {
    await s.init();
    if (!s.rice.ready || !s.lesions.ready) throw StateError('assets/rice has no model');
    await models(s);
    await fastPath();
    await pictures(s);
    say('ALL DONE');
  } catch (e, st) {
    say('ALL FAILED $e $st');
  }
}

/// the same photos as on the computer: same answers? how long?
Future<void> models(AppState s) async {
  final want = jsonDecode(utf8.decode(await get('expected.json'))) as List;
  var worst = 0.0, same = 0;
  final ms = <int>[], leaf = <int>[];
  for (final w in want) {
    final photo = shrinkForUpload(await get(w['file'] as String)); // what the app does to every photo first
    final clock = Stopwatch()..start();
    final p = await s.rice.probabilities(photo);
    ms.add(clock.elapsedMilliseconds);
    clock.reset();
    await s.rice.leafMap(photo);
    leaf.add(clock.elapsedMilliseconds);
    final e = [for (final x in w['probs'] as List) (x as num).toDouble()];
    for (var i = 0; i < p.length; i++) {
      worst = math.max(worst, (p[i] - e[i]).abs());
    }
    if (top(p) == top(e)) same++;
  }
  say('DEVICE ${jsonEncode({'photos': want.length, 'same_answer': same, 'max_diff': worst, 'median_ms': median(ms), 'median_leaf_ms': median(leaf), 'all_ms': ms})}');
  final boxes = jsonDecode(utf8.decode(await get('lesions.json'))) as Map<String, dynamic>;
  final lms = <int>[];
  var number = 0;
  for (final MapEntry(key: file, value: b) in boxes.entries) {
    final photo = shrinkForUpload(await get(file));
    final clock = Stopwatch()..start();
    final (_, got) = await s.lesions.find(photo);
    lms.add(clock.elapsedMilliseconds);
    if (got.length == (b as List).length) number++;
  }
  say('DEVICE LESIONS ${jsonEncode({'photos': boxes.length, 'same_number': number, 'median_ms': median(lms)})}');
}

/// the network alone, with the default kernels and with XNNPACK
Future<void> fastPath() async {
  final photo = shrinkForUpload(await get('0.jpg'));
  final v = riceViewsOf((photo, 432, Float32List(leafMapSide * leafMapSide)));
  for (final fast in [false, true]) {
    final o = InterpreterOptions()..threads = 4;
    if (fast) o.addDelegate(XNNPackDelegate(options: XNNPackDelegateOptions(numThreads: 4)));
    final m = await Interpreter.fromAsset('assets/rice/model_fp16.tflite', options: o);
    final out = [List<double>.filled(5, 0)], ms = <int>[];
    for (var k = 0; k < 4; k++) {
      final clock = Stopwatch()..start();
      m.runForMultipleInputs([for (final t in m.getInputTensors()) Float32List.fromList([for (final b in t.shape[1] == 512 ? v.blade : v.whole) b.toDouble()]).buffer], {0: out});
      if (k > 0) ms.add(clock.elapsedMilliseconds);
    }
    say('SPEED ${jsonEncode({'xnnpack': fast, 'median_ms': median(ms), 'probs': out.first})}');
    m.close();
  }
}

/// the first test photo of each class, in file order
Future<void> pictures(AppState s) async {
  await s.setMyCrops(const ['rice']);
  final seen = <String>{};
  for (final w in jsonDecode(utf8.decode(await get('expected.json'))) as List) {
    if (!seen.add(w['label'] as String)) continue;
    final o = await s.diagnose([await get(w['file'] as String)], 'rice');
    for (final lang in ['en', 'bn']) {
      await s.setPrefs(lang: lang);
      page.value = MaterialApp(
          key: UniqueKey(), debugShowCheckedModeBanner: false, theme: buildTheme(), locale: Locale(lang),
          supportedLocales: const [Locale('bn'), Locale('en')], localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: ResultPage(record: o.record));
      await Future<void>.delayed(const Duration(seconds: 15)); // the boxes come a moment later
      say('SHOT ${lang}_${seen.length - 1} ${jsonEncode({'file': w['file'], 'label': w['label'], 'verdict': o.record.verdict.name, 'top': [for (final c in o.record.top) c.toJson()]})}');
      await Future<void>.delayed(const Duration(seconds: 8));
    }
  }
  page.value = const LeafDoctorApp();
  await Future<void>.delayed(const Duration(seconds: 8));
  say('SHOT home {}');
  await Future<void>.delayed(const Duration(seconds: 8));
}
