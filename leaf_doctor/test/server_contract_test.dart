// The app's real network code against a running server (the supervisor's "message passes
// through the server" path). Skipped unless LEAF_SERVER is set:
//   python server/run_demo.py                      (in one terminal)
//   set LEAF_SERVER=http://127.0.0.1:8000 && flutter test test/server_contract_test.dart
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:leaf_doctor/core/api.dart';
import 'package:leaf_doctor/core/preprocess.dart';
import 'package:leaf_doctor/core/verdict.dart';

void main() {
  final server = Platform.environment['LEAF_SERVER'];
  final skip = server == null ? 'set LEAF_SERVER to a running server' : false;
  final photo = File('../fieldtest/data/riceleafbd/bacterial_leaf_blight/00000.jpg');

  test('diagnose -> expert thread -> feedback -> delete, exactly as the app calls it', () async {
    final api = LeafApi(server!);
    expect(await api.reachable(), isTrue);

    // the app shrinks and strips EXIF before upload; do the same
    final up = shrinkForUpload(Uint8List.fromList(photo.readAsBytesSync()));
    final a = await api.diagnose([up, up], crop: 'rice', lang: 'bn');
    expect(a.caseId, isNotEmpty);
    expect(a.accessKey, isNotEmpty);
    expect(a.top, isNotEmpty);
    expect(a.top.every((c) => c.confidence >= 0 && c.confidence <= 1), isTrue);
    expect(a.message, matches(RegExp(r'[ঀ-৿]')), reason: 'the answer must come back in Bangla');
    if (a.verdict == Verdict.disease) expect(a.advice?['steps'], isNotEmpty);

    await api.ask(a.caseId, a.accessKey, 'কত দিন ধরে এমন হচ্ছে বলুন?');
    final t = await api.thread(a.caseId, a.accessKey);
    expect(t.map((m) => m.body), contains('কত দিন ধরে এমন হচ্ছে বলুন?'));

    await api.feedback(a.caseId, a.accessKey, correct: false, trueLabel: 'rice__bacterial_leaf_blight');

    // someone else's key must not open the case
    await expectLater(api.thread(a.caseId, 'not-the-key'), throwsA(isA<ApiException>()));

    await api.delete(a.caseId, a.accessKey);
    await expectLater(api.thread(a.caseId, a.accessKey), throwsA(isA<ApiException>()));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));
}
