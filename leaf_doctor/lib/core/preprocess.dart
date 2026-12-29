/// Photo -> model input. Must match notebook cell 28.6 and server/app/engine.py:
/// decode -> EXIF orientation -> RGB -> squash-resize to size x size (no crop)
/// -> float32 raw 0..255 (normalisation and temperature are inside the model).
library;

import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'lesions.dart';
import 'vein.dart';

/// NHWC float32 for the TFLite file (onnx2tf transposes the NCHW export to NHWC).
Float32List preprocessNhwc(Uint8List bytes, int size) {
  final rgb = resizedRgb(bytes, size);
  final out = Float32List(size * size * 3);
  for (var i = 0; i < out.length; i++) {
    out[i] = rgb[i].toDouble();
  }
  return out;
}

/// 8-bit RGB bytes, row-major, after orientation and resize.
Uint8List resizedRgb(Uint8List bytes, int size) {
  final upright = img.bakeOrientation(_decode(bytes));
  // average = box filter when shrinking; closest to PIL's antialiased bilinear
  final small = img.copyResize(upright,
      width: size, height: size, interpolation: img.Interpolation.average);
  return small.convert(format: img.Format.uint8, numChannels: 3).getBytes(order: img.ChannelOrder.rgb);
}

/// Shrink a camera photo before upload: long side <= [maxSide], JPEG q85.
/// A 12 MP photo (~4 MB) becomes ~150-250 KB, which matters on rural 3G/4G.
Uint8List shrinkForUpload(Uint8List bytes, {int maxSide = 1024}) {
  var im = img.bakeOrientation(_decode(bytes));
  if (im.width > maxSide || im.height > maxSide) {
    im = im.width >= im.height
        ? img.copyResize(im, width: maxSide, interpolation: img.Interpolation.average)
        : img.copyResize(im, height: maxSide, interpolation: img.Interpolation.average);
  }
  im.exif.clear(); // no GPS or camera data leaves the phone
  return img.encodeJpg(im, quality: 85);
}

/// package:image returns null for some bad input and throws RangeError for other bad
/// input (it probes every format); either way the caller gets one FormatException.
img.Image _decode(Uint8List bytes) {
  img.Image? d;
  try {
    d = img.decodeImage(bytes);
  } catch (_) {
    d = null;
  }
  if (d == null) throw const FormatException('not an image');
  return d;
}

Rgb _rgb(Uint8List bytes) {
  final im = img.bakeOrientation(_decode(bytes)).convert(format: img.Format.uint8, numChannels: 3);
  return Rgb(im.width, im.height, im.getBytes(order: img.ChannelOrder.rgb));
}

/// Photo -> input of the leaf finder: 320 x 320, 0..1.
Float32List finderInputOf(Uint8List bytes) => Float32List.fromList([for (final v in wholeView(_rgb(bytes), finderSide)) v / 255]);

/// Photo, side of the whole view and leaf map -> the three inputs of the rice model.
RiceViews riceViewsOf((Uint8List, int, Float32List) a) => riceViews(_rgb(a.$1), a.$3, a.$2);

/// Photo -> input of the lesion detector, width and height of the photo.
(Float32List, int, int) lesionInputOf(Uint8List bytes) {
  final im = _rgb(bytes);
  return (letterbox(im), im.w, im.h);
}
