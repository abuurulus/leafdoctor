/// YOLOv8-Nano on the phone: where is the leaf damaged? The classifier names the disease, so the class of a box is
/// not used. Same steps and limits as thesis/code/export_det.py, which chose them on training photos.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'vein.dart';

const lesionSide = 416, _conf = 0.15, _iou = 0.5;

/// Edges in shares of the photo.
typedef Lesion = ({double score, double x0, double y0, double x1, double y1});

(int, int, int, int) _place(int w, int h) {
  final r = lesionSide / math.max(w, h), nw = (w * r).round(), nh = (h * r).round();
  return ((lesionSide - nw) ~/ 2, (lesionSide - nh) ~/ 2, nw, nh);
}

/// The photo in the middle of a grey square, values 0 to 1.
Float32List letterbox(Rgb im) {
  final (x, y, w, h) = _place(im.w, im.h);
  final small = areaResize(Float32List.fromList([for (final v in im.px) v.toDouble()]), im.w, im.h, w, h, 3);
  final out = Float32List(lesionSide * lesionSide * 3)..fillRange(0, lesionSide * lesionSide * 3, 114 / 255);
  for (var i = 0; i < h; i++) {
    for (var j = 0; j < w * 3; j++) {
      out[((y + i) * lesionSide + x) * 3 + j] = small[i * w * 3 + j] / 255;
    }
  }
  return out;
}

/// Network output (4 box values and one score per class, for every anchor) -> boxes, surest first, overlaps removed.
List<Lesion> lesionsFrom(List<List<double>> o, int photoW, int photoH) {
  final (x, y, w, h) = _place(photoW, photoH);
  final all = <Lesion>[];
  for (var a = 0; a < o.first.length; a++) {
    var s = 0.0;
    for (var c = 4; c < o.length; c++) {
      s = math.max(s, o[c][a]);
    }
    if (s < _conf) continue;
    double share(double v, int off, int n) => ((v - off) / n).clamp(0.0, 1.0);
    all.add((score: s, x0: share(o[0][a] - o[2][a] / 2, x, w), y0: share(o[1][a] - o[3][a] / 2, y, h),
        x1: share(o[0][a] + o[2][a] / 2, x, w), y1: share(o[1][a] + o[3][a] / 2, y, h)));
  }
  all.sort((p, q) => q.score.compareTo(p.score));
  double area(Lesion b) => (b.x1 - b.x0) * (b.y1 - b.y0);
  double overlap(Lesion p, Lesion q) {
    final i = math.max(0.0, math.min(p.x1, q.x1) - math.max(p.x0, q.x0)) * math.max(0.0, math.min(p.y1, q.y1) - math.max(p.y0, q.y0));
    return i / (area(p) + area(q) - i);
  }

  final keep = <Lesion>[];
  for (final b in all) {
    if (area(b) > 0 && keep.every((k) => overlap(b, k) < _iou)) keep.add(b);
  }
  return keep;
}

/// Only the boxes of the leaf in front: at least half of the box lies on it, or at least half of it lies in the box (a leaf
/// that crosses the photo). [leaf] is the answer of the leaf finder; without a leaf in front (a bunch of plants) every box
/// counts. Same rule as on_front in thesis/code/export_det.py.
List<Lesion> onFront(List<Lesion> boxes, Float32List leaf) {
  const s = leafMapSide, n = 8; // n x n points in every box
  final m = frontOnly(leaf);
  final area = m.where((v) => v > 0.5).length / m.length; // share of the photo that the leaf covers
  if (area == 0) return boxes;
  int cell(double a, double b, int i) => ((a + (i + 0.5) / n * (b - a)) * s).floor().clamp(0, s - 1);
  bool on(Lesion b) {
    var hits = 0;
    for (var i = 0; i < n * n; i++) {
      if (m[cell(b.y0, b.y1, i ~/ n) * s + cell(b.x0, b.x1, i % n)] > 0.5) hits++;
    }
    final share = hits / (n * n), box = (b.x1 - b.x0) * (b.y1 - b.y0);
    return share >= 0.5 || share * box >= 0.5 * area;
  }

  return [for (final b in boxes) if (on(b)) b];
}
