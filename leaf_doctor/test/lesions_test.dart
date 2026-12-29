// Same made-up case as the self-check of thesis/code/export_det.py.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:leaf_doctor/core/lesions.dart';
import 'package:leaf_doctor/core/vein.dart';

void main() {
  test('two boxes on one spot become one, the surest', () {
    final o = [[100.0, 104.0, 300.0], [100.0, 100.0, 200.0], [40.0, 40.0, 20.0], [20.0, 20.0, 20.0], for (var c = 0; c < 5; c++) [.3, .5, .2]];
    final b = lesionsFrom(o, 416, 416);
    expect([for (final x in b) x.score], [.5, .2]);
    expect(b.first.x0, closeTo(84 / 416, 1e-9));
    expect(lesionsFrom([for (final r in o) [for (final v in r) v * (o.indexOf(r) < 4 ? 1 : .2)]], 416, 416), isEmpty);
  });

  test('a box on a background leaf is dropped, but not in a bunch of plants', () {
    final leaf = Float32List(leafMapSide * leafMapSide), boxes = [(score: .9, x0: .4, y0: .4, x1: .6, y1: .6), (score: .8, x0: .0, y0: .0, x1: .2, y1: .2), (score: .7, x0: .0, y0: .0, x1: 1.0, y1: 1.0)];
    expect(onFront(boxes, leaf), boxes);
    for (var y = 0; y < leafMapSide; y++) {
      leaf.fillRange(y * leafMapSide + 35, y * leafMapSide + 45, .9);
    }
    expect(onFront(boxes, leaf), [boxes[0], boxes[2]]); // the last box holds the whole leaf
  });

  test('a portrait photo stands in the middle of the grey square', () {
    final x = letterbox(Rgb(300, 600, Uint8List(300 * 600 * 3)..fillRange(0, 300 * 600 * 3, 255)));
    double at(int row, int col) => x[(row * lesionSide + col) * 3];
    expect([at(200, 103), at(200, 104), at(200, 311), at(200, 312)], [closeTo(114 / 255, 1e-6), closeTo(1, 1e-5), closeTo(1, 1e-5), closeTo(114 / 255, 1e-6)]);
  });
}
