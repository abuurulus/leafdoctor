// On a phone or emulator: does RiceVeinNet answer like PyTorch, and how long does one photo take?
//   python -m http.server 8765 --directory <folder with the device files of thesis/code/export.py and export_det.py>
//   flutter test integration_test/rice_test.dart -d <device> [--dart-define=PARITY=http://<pc address>:8765]
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:leaf_doctor/core/offline_model.dart';
import 'package:leaf_doctor/core/preprocess.dart';

const host = String.fromEnvironment('PARITY', defaultValue: 'http://10.0.2.2:8765');

Future<Uint8List> get(String f) async => consolidateHttpClientResponseBytes(await (await HttpClient().getUrl(Uri.parse('$host/$f'))).close());

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('rice model on the device', (t) async {
    final m = RiceModel();
    expect(await m.load(), isTrue, reason: 'assets/rice has no model');
    final want = jsonDecode(utf8.decode(await get('expected.json'))) as List;
    var worst = 0.0, same = 0;
    final ms = <int>[];
    for (final w in want) {
      final photo = shrinkForUpload(await get(w['file'] as String)); // what the app does to every photo first
      final clock = Stopwatch()..start();
      final p = await m.probabilities(photo);
      ms.add(clock.elapsedMilliseconds);
      final e = [for (final x in w['probs'] as List) (x as num).toDouble()];
      for (var i = 0; i < p.length; i++) {
        worst = math.max(worst, (p[i] - e[i]).abs());
      }
      int top(List<double> v) => v.indexOf(v.reduce(math.max));
      if (top(p) == top(e)) same++;
    }
    ms.sort();
    debugPrint('DEVICE ${jsonEncode({'photos': want.length, 'same_answer': same, 'max_diff': worst, 'median_ms': ms[ms.length ~/ 2], 'first_to_last_ms': ms})}');
    expect(same, want.length);
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('lesion detector on the device', (t) async {
    final f = LesionFinder();
    await f.load();
    expect(f.ready, isTrue, reason: 'assets/rice has no lesions.tflite');
    final want = jsonDecode(utf8.decode(await get('lesions.json'))) as Map<String, dynamic>;
    var same = 0;
    final ms = <int>[];
    for (final MapEntry(key: file, value: boxes) in want.entries) {
      final photo = shrinkForUpload(await get(file));
      final clock = Stopwatch()..start();
      final (_, got) = await f.find(photo);
      ms.add(clock.elapsedMilliseconds);
      if (got.length == (boxes as List).length) same++;
    }
    ms.sort();
    debugPrint('DEVICE LESIONS ${jsonEncode({'photos': want.length, 'same_number': same, 'median_ms': ms[ms.length ~/ 2]})}');
    expect(same, greaterThanOrEqualTo(want.length - 1)); // a score next to the limit may fall on the other side
  }, timeout: const Timeout(Duration(minutes: 10)));
}
