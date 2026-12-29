// The phone's vein alignment must agree with the Python version the model was trained with.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:leaf_doctor/core/vein.dart';

void main() {
  const dir = 'test/fixtures/vein';
  final want = jsonDecode(File('$dir/expected.json').readAsStringSync()) as List;
  for (var i = 0; i < want.length; i++) {
    test('photo $i matches vein.py', () {
      final e = want[i] as Map<String, dynamic>;
      double n(String k) => (e[k] as num).toDouble();
      final im = Rgb(e['w'] as int, e['h'] as int, File('$dir/$i.rgb').readAsBytesSync());
      final leaf = Float32List.fromList([for (final v in base64Decode(e['leaf'] as String)) v / 255]);
      final b = findBlade(im, frontOnly(leaf));
      expect(b.single, e['single'], reason: 'one leaf or a bunch');
      final turn = (b.angle - n('angle') + math.pi / 2) % math.pi - math.pi / 2;
      expect(turn.abs() * 180 / math.pi, lessThan(0.5), reason: 'angle');
      expect((b.width / n('width') - 1).abs(), lessThan(0.03), reason: 'width ${b.width} vs ${n('width')}');
      expect(b.cx, closeTo(n('cx'), 4));
      expect(b.cy, closeTo(n('cy'), 4));
      final v = riceViews(im, leaf);
      for (var k = 0; k < 4; k++) {
        expect(v.gate[k], closeTo(((e['q'] as List)[k] as num).toDouble(), 0.02), reason: 'gate $k');
      }
      double diff(List<int> got, List<dynamic> exp, int stepY) {
        var s = 0.0, m = 0;
        for (var y = 0; y < got.length ~/ (256 * 3); y += stepY) {
          for (var x = 0; x < 256; x += 32) {
            for (var c = 0; c < 3; c++) {
              s += (got[(y * 256 + x) * 3 + c] - (exp[m++] as num)).abs();
            }
          }
        }
        return s / m;
      }

      expect(diff(v.whole, e['whole'] as List, 32), lessThan(1.0), reason: 'whole view');
      expect(diff(v.blade, e['blade'] as List, 64), lessThan(6.0), reason: 'blade view');
      expect(riceViews(im, leaf, 432).whole.length, 432 * 432 * 3, reason: 'larger whole view');
    });
  }
}
