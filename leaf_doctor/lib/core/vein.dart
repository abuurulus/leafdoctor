/// Vein alignment on the phone: turns the leaf in front so that its parallel veins are vertical.
/// Port of thesis/code/vein.py (same steps and constants); test/vein_test.dart checks both give the same answer.
library;

import 'dart:math' as math;
import 'dart:typed_data';

const _side = 512, _margin = 1.12, _aspect = 2, _minLeaf = 0.005;
const finderSide = 320, leafMapSide = 80; // the leaf finder sees 320 x 320 pixels and answers with 80 x 80 numbers

class Rgb {
  final int w, h;
  final Uint8List px; // RGB, row-major
  const Rgb(this.w, this.h, this.px);
}

class Blade {
  final double angle, cx, cy, width, coherence; // radians and input pixels
  final bool single; // one leaf in front, or a bunch of plants
  const Blade(this.angle, this.cx, this.cy, this.width, this.coherence, this.single);
}

/// Everything the rice model needs: the squashed whole photo, the upright leaf and the four gate numbers.
class RiceViews {
  final Uint8List whole, blade; // square (256 or 432, the model decides) and 512 x 256 (rows x columns), RGB
  final Float32List gate; // coherence, leaf width / short side, sharpness, one leaf in front (1) or a bunch (0)
  const RiceViews(this.whole, this.blade, this.gate);
}

/// The whole photo squashed to a square: input of the leaf finder and of the rice model.
Uint8List wholeView(Rgb photo, int side) => _round(areaResize(_floats(photo.px), photo.w, photo.h, side, side, 3));

/// [leaf]: answer of the leaf finder, 80 x 80 numbers from 0 to 1.
RiceViews riceViews(Rgb photo, Float32List leaf, [int whole = 256]) {
  final b = findBlade(photo, frontOnly(leaf)), blade = alignedView(photo, b, 256);
  return RiceViews(wholeView(photo, whole), blade,
      Float32List.fromList([b.coherence, b.width / math.min(photo.w, photo.h), math.log(1 + _laplacianVar(blade, 256, 512)) / 10, b.single ? 1 : 0]));
}

/// Only the leaf with the highest total certainty, with its edge at 0.5; all zero = no leaf in front.
/// A finder that is unsure gives low values everywhere, so the cut-off follows its strongest answer.
Float32List frontOnly(Float32List m) {
  const s = leafMapSide;
  final out = Float32List(s * s), seen = Uint8List(s * s), top = m.reduce(math.max), cut = math.min(0.5, 0.5 * top);
  if (top < 0.2) return out;
  var best = <int>[], bestSum = 0.0;
  for (var i = 0; i < m.length; i++) {
    if (seen[i] == 1 || m[i] <= cut) continue;
    final part = [i];
    var sum = 0.0;
    seen[i] = 1;
    for (var j = 0; j < part.length; j++) {
      final y = part[j] ~/ s, x = part[j] % s;
      sum += m[part[j]];
      for (var v = math.max(0, y - 1); v <= math.min(s - 1, y + 1); v++) {
        for (var u = math.max(0, x - 1); u <= math.min(s - 1, x + 1); u++) {
          final k = v * s + u;
          if (seen[k] == 1 || m[k] <= cut) continue;
          seen[k] = 1;
          part.add(k);
        }
      }
    }
    if (sum > bestSum) (best, bestSum) = (part, sum);
  }
  if (best.length < 0.01 * s * s) return out;
  for (final i in best) {
    out[i] = math.min(1, m[i] / (2 * cut));
  }
  return out;
}

Float32List _floats(Uint8List a) => Float32List.fromList([for (final v in a) v.toDouble()]);
Uint8List _round(Float32List a) => Uint8List.fromList([for (final v in a) v.round().clamp(0, 255)]);

/// Mean over the exact source area of every target pixel (OpenCV INTER_AREA). Both sizes must shrink.
Float32List areaResize(Float32List src, int w, int h, int nw, int nh, int ch) {
  Float32List pass(Float32List a, int lines, int len, int n, int stepLine, int stepPx, int outLine, int outPx, int size) {
    final out = Float32List(size), k = len / n;
    for (var i = 0; i < n; i++) {
      final a0 = i * k, a1 = (i + 1) * k;
      final p0 = a0.floor(), p1 = math.min(a1.ceil(), len);
      for (var p = p0; p < p1; p++) {
        final f = (math.min(a1, p + 1.0) - math.max(a0, p.toDouble())) / k;
        if (f <= 0) continue;
        for (var l = 0; l < lines; l++) {
          final s = l * stepLine + p * stepPx, o = l * outLine + i * outPx;
          for (var c = 0; c < ch; c++) {
            out[o + c] += a[s + c] * f;
          }
        }
      }
    }
    return out;
  }

  final x = nw == w ? src : pass(src, h, w, nw, w * ch, ch, nw * ch, ch, nw * h * ch);
  return nh == h ? x : pass(x, nw, h, nh, ch, nw * ch, ch, nw * ch, nw * nh * ch);
}

int _mirror(int i, int n) => i < 0 ? -i : (i >= n ? 2 * n - 2 - i : i); // reflect without repeating the edge

Float32List _conv(Float32List a, int w, int h, List<double> kx, List<double> ky) {
  final rx = kx.length ~/ 2, ry = ky.length ~/ 2, t = Float32List(w * h), out = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    final o = y * w;
    for (var x = 0; x < w; x++) {
      var s = 0.0;
      if (x >= rx && x < w - rx) {
        for (var k = -rx; k <= rx; k++) {
          s += a[o + x + k] * kx[k + rx];
        }
      } else {
        for (var k = -rx; k <= rx; k++) {
          s += a[o + _mirror(x + k, w)] * kx[k + rx];
        }
      }
      t[o + x] = s;
    }
  }
  for (var y = 0; y < h; y++) {
    final o = y * w;
    for (var k = -ry; k <= ry; k++) {
      final q = _mirror(y + k, h) * w, f = ky[k + ry];
      for (var x = 0; x < w; x++) {
        out[o + x] += t[q + x] * f;
      }
    }
  }
  return out;
}

Float32List _gauss(Float32List a, int w, int h, double s) {
  final n = ((s * 8 + 1).round()) | 1, r = n ~/ 2;
  final k = [for (var i = -r; i <= r; i++) math.exp(-i * i / (2 * s * s))];
  final sum = k.reduce((x, y) => x + y);
  final g = [for (final v in k) v / sum];
  return _conv(a, w, h, g, g);
}

double _percentile(List<double> sorted, double p) {
  final i = p / 100 * (sorted.length - 1), lo = i.floor();
  return sorted[lo] + (sorted[math.min(lo + 1, sorted.length - 1)] - sorted[lo]) * (i - lo);
}

/// The leaf map stretched over the photo (OpenCV INTER_LINEAR).
Float32List _stretch(Float32List m, int w, int h) {
  const s = leafMapSide;
  final out = Float32List(w * h);
  for (var y = 0, i = 0; y < h; y++) {
    final fy = ((y + 0.5) * s / h - 0.5).clamp(0.0, s - 1.0), y0 = fy.floor(), y1 = math.min(y0 + 1, s - 1), b = fy - y0;
    for (var x = 0; x < w; x++, i++) {
      final fx = ((x + 0.5) * s / w - 0.5).clamp(0.0, s - 1.0), x0 = fx.floor(), x1 = math.min(x0 + 1, s - 1), a = fx - x0;
      out[i] = (m[y0 * s + x0] * (1 - a) + m[y0 * s + x1] * a) * (1 - b) + (m[y1 * s + x0] * (1 - a) + m[y1 * s + x1] * a) * b;
    }
  }
  return out;
}

Blade findBlade(Rgb im, Float32List leaf) {
  final k = _side / math.max(im.w, im.h), w = math.max(1, (im.w * k).round()), h = math.max(1, (im.h * k).round()), n = w * h;
  final small = areaResize(_floats(im.px), im.w, im.h, w, h, 3);
  var g = Float32List(n);
  for (var i = 0; i < n; i++) {
    g[i] = (0.299 * small[3 * i].round() + 0.587 * small[3 * i + 1].round() + 0.114 * small[3 * i + 2].round()).roundToDouble();
  }
  g = _gauss(g, w, h, 1);
  const d = [-1.0 / 32, 0.0, 1.0 / 32], s = [3.0, 10.0, 3.0]; // Scharr derivative / 32
  final gx = _conv(g, w, h, d, s), gy = _conv(g, w, h, s, d);
  final xx = Float32List(n), yy = Float32List(n), xy = Float32List(n), e0 = Float32List(n);
  for (var i = 0; i < n; i++) {
    xx[i] = gx[i] * gx[i];
    yy[i] = gy[i] * gy[i];
    xy[i] = gx[i] * gy[i];
    e0[i] = xx[i] + yy[i];
  }
  final a = _gauss(xx, w, h, 6), b = _gauss(yy, w, h, 6), c = _gauss(xy, w, h, 6), le = _gauss(e0, w, h, 2.5);
  for (var i = 0; i < n; i++) {
    le[i] = math.log(le[i] + 1e-3);
  }
  final sorted = Float32List.fromList(le)..sort();
  final lo = _percentile(sorted, 25), hi = _percentile(sorted, 85);
  final c2 = Float32List(n), s2 = Float32List(n), wt = Float32List(n);
  for (var i = 0; i < n; i++) {
    final u = a[i] - b[i], v = 2 * c[i], m = math.sqrt(u * u + v * v), coh = m / (a[i] + b[i] + 1e-3);
    c2[i] = -u / (m + 1e-6);
    s2[i] = -v / (m + 1e-6);
    wt[i] = ((le[i] - lo) / (hi - lo + 1e-6)).clamp(0.0, 1.0) * coh * coh;
  }
  final m = _stretch(leaf, w, h), single = m.where((v) => v > 0.5).length >= _minLeaf * n;
  final ms = math.min(w, h).toDouble(), sg = 0.35 * ms, ww = Float32List(n), mx = (w - 1) / 2, my = (h - 1) / 2;
  var cs = 0.0, sn = 0.0, tot = 0.0;
  for (var y = 0, i = 0; y < h; y++) {
    for (var x = 0; x < w; x++, i++) {
      final dx = x - mx, dy = y - my;
      ww[i] = wt[i] * math.exp(-(dx * dx + dy * dy) / (2 * sg * sg)) * (single ? m[i] : 1);
      cs += ww[i] * c2[i];
      sn += ww[i] * s2[i];
      tot += ww[i];
    }
  }
  for (var it = 0; it < 5; it++) {
    final d = math.sqrt(cs * cs + sn * sn) + 1e-9, uc = cs / d, us = sn / d;
    cs = sn = 0;
    for (var i = 0; i < n; i++) {
      final q = (c2[i] * uc + s2[i] * us).clamp(0.0, 1.0), f = ww[i] * q * q * q * q;
      cs += f * c2[i];
      sn += f * s2[i];
    }
  }
  final t = 0.5 * math.atan2(sn, cs), ct = math.cos(t), st = math.sin(t), coherence = math.sqrt(cs * cs + sn * sn) / (tot + 1e-9);
  var u0 = 0.0, v0 = 0.0, width = 0.5 * ms;
  if (single) {
    // cut the leaf into slices of 4 pixels along the veins; every slice has two edges
    var low = double.infinity, high = -double.infinity;
    for (var y = 0, i = 0; y < h; y++) {
      for (var x = 0; x < w; x++, i++) {
        if (m[i] <= 0.5) continue;
        final v = (x - mx) * ct + (y - my) * st;
        low = math.min(low, v);
        high = math.max(high, v);
      }
    }
    final ns = ((high - low) / 4).floor() + 1, count = Int32List(ns), a0 = Float64List(ns)..fillRange(0, ns, double.infinity), a1 = Float64List(ns)..fillRange(0, ns, -double.infinity);
    for (var y = 0, i = 0; y < h; y++) {
      for (var x = 0; x < w; x++, i++) {
        if (m[i] <= 0.5) continue;
        final dx = x - mx, dy = y - my, u = -dx * st + dy * ct, k = ((dx * ct + dy * st - low) / 4).floor();
        count[k]++;
        a0[k] = math.min(a0[k], u);
        a1[k] = math.max(a1[k], u);
      }
    }
    final limit = 0.35 * _percentile([for (final c in count) if (c > 0) c.toDouble()]..sort(), 90); // leave out the thin tip and stray pieces
    final keep = [for (var k = 0; k < ns; k++) if (count[k] >= limit) k];
    double at(int k) => low + 4 * k + 2;
    final v1 = at(keep.first), v2 = at(keep.last);
    for (var it = 0; it < 3; it++) { // window as near the photo centre as possible, but on the leaf
      final half = width * _margin * _aspect / 2;
      v0 = v2 - v1 > 2 * half ? math.min(math.max(0, v1 + half), v2 - half) : (v1 + v2) / 2;
      var on = [for (final k in keep) if ((at(k) - v0).abs() <= half) k];
      if (on.isEmpty) {
        final best = keep.map((k) => (at(k) - v0).abs()).reduce(math.min);
        on = [for (final k in keep) if ((at(k) - v0).abs() <= best + 1) k];
      }
      u0 = _percentile([for (final k in on) a0[k] + a1[k]]..sort(), 50) / 2;
      width = math.max(_percentile([for (final k in on) a1[k] - a0[k]]..sort(), 90), 0.2 * ms); // floor: never a sliver
    }
  }
  return Blade(t, (mx - u0 * st + v0 * ct) / k, (my + u0 * ct + v0 * st) / k, width / k, coherence, single);
}

/// The blade, upright, [outW] pixels across the veins and twice as many along them; outside the photo: grey 114.
Uint8List alignedView(Rgb im, Blade b, int outW) {
  final s = outW / (b.width * _margin), outH = outW * _aspect, t = b.angle < 0 ? b.angle + math.pi : b.angle, st = math.sin(t), ct = math.cos(t);
  var src = _floats(im.px), w = im.w, h = im.h, f = 1.0;
  if (s < 0.5) {
    f = 2 * s;
    w = math.max(1, (im.w * f).round());
    h = math.max(1, (im.h * f).round());
    src = areaResize(src, im.w, im.h, w, h, 3);
  }
  final out = Uint8List(outW * outH * 3), si = f / s;
  for (var y = 0, o = 0; y < outH; y++) {
    for (var x = 0; x < outW; x++, o += 3) {
      final p = x - outW / 2, q = y - outH / 2; // inverse of the rotation in vein.py matrix()
      final sx = b.cx * f + (st * p + ct * q) * si, sy = b.cy * f + (-ct * p + st * q) * si;
      final x0 = sx.floor(), y0 = sy.floor(), fx = sx - x0, fy = sy - y0;
      for (var c = 0; c < 3; c++) {
        double at(int xx, int yy) => xx < 0 || yy < 0 || xx >= w || yy >= h ? 114 : src[(yy * w + xx) * 3 + c];
        final v = (at(x0, y0) * (1 - fx) + at(x0 + 1, y0) * fx) * (1 - fy) + (at(x0, y0 + 1) * (1 - fx) + at(x0 + 1, y0 + 1) * fx) * fy;
        out[o + c] = v.round().clamp(0, 255);
      }
    }
  }
  return out;
}

double _laplacianVar(Uint8List rgb, int w, int h) {
  final g = Int32List(w * h);
  for (var i = 0; i < g.length; i++) {
    g[i] = (0.299 * rgb[3 * i] + 0.587 * rgb[3 * i + 1] + 0.114 * rgb[3 * i + 2]).round();
  }
  var s = 0.0, s2 = 0.0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final v = (g[_mirror(y - 1, h) * w + x] + g[_mirror(y + 1, h) * w + x] + g[y * w + _mirror(x - 1, w)] + g[y * w + _mirror(x + 1, w)] - 4 * g[y * w + x]).toDouble();
      s += v;
      s2 += v * v;
    }
  }
  final m = s / g.length;
  return s2 / g.length - m * m;
}
