// Camera image -> model input, without converting the whole image to RGB
// (ON_DEVICE_ENGINE.md part 5).
//
// A CameraFrame keeps the raw planes as they came from the camera and knows
// how to make them upright: rotate clockwise by [rotation], then mirror (like
// cv2.flip(frame, 1) in Python). Every model then samples only the pixels it
// needs (crop + resize + rotate in one step) with [fillTensor].
//
// The ONLY difference between Android and iOS is here: YUV420 vs BGRA8888.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:camera/camera.dart';

/// A 2D affine map: (x, y) -> (a*x + b*y + c, d*x + e*y + f).
class Affine {
  const Affine(this.a, this.b, this.c, this.d, this.e, this.f);
  final double a, b, c, d, e, f;

  Offset apply(double x, double y) => Offset(a * x + b * y + c, d * x + e * y + f);

  /// Tensor pixel -> frame pixel for a square crop of [size] x [size] pixels
  /// of the frame, centered at [center], turned by [rotation] radians,
  /// into a [tensorSize] x [tensorSize] tensor. (MediaPipe's rotated ROI.)
  factory Affine.rotatedCrop(Offset center, double size, double rotation, int tensorSize) {
    final k = size / tensorSize;
    final cos = math.cos(rotation), sin = math.sin(rotation);
    final half = tensorSize / 2;
    // frame = center + R * ((t - half) * k)
    return Affine(
      cos * k, -sin * k, center.dx - (cos * half - sin * half) * k,
      sin * k, cos * k, center.dy - (sin * half + cos * half) * k,
    );
  }

  /// Tensor pixel -> frame pixel for the whole [w] x [h] frame fitted into a
  /// [tensorSize] square, keeping the aspect ratio (black bars = letterbox).
  factory Affine.letterbox(int w, int h, int tensorSize) {
    final scale = math.max(w, h) / tensorSize;
    final padX = (tensorSize - w / scale) / 2;
    final padY = (tensorSize - h / scale) / 2;
    return Affine(scale, 0, -padX * scale, 0, scale, -padY * scale);
  }
}

/// One camera image. Valid only while the camera callback runs (the planes
/// are not copied).
class CameraFrame {
  CameraFrame.yuv420({
    required this.rawWidth,
    required this.rawHeight,
    required Uint8List y,
    required Uint8List u,
    required Uint8List v,
    required int yRowStride,
    required int uvRowStride,
    required int uvPixelStride,
    this.rotation = 0,
    this.mirror = false,
  })  : _y = y,
        _u = u,
        _v = v,
        _yRow = yRowStride,
        _uvRow = uvRowStride,
        _uvPixel = uvPixelStride,
        _bgra = null,
        _bgraRow = 0 {
    _checkRotation();
  }

  CameraFrame.bgra({
    required this.rawWidth,
    required this.rawHeight,
    required Uint8List bytes,
    required int rowStride,
    this.rotation = 0,
    this.mirror = false,
  })  : _bgra = bytes,
        _bgraRow = rowStride,
        _y = null,
        _u = null,
        _v = null,
        _yRow = 0,
        _uvRow = 0,
        _uvPixel = 0 {
    _checkRotation();
  }

  /// From the camera plugin's image. [rotation] = clockwise degrees that make
  /// the image upright (front camera in portrait on Android: the sensor
  /// orientation, usually 270). [mirror] = true for the front camera.
  factory CameraFrame.fromCameraImage(CameraImage image,
      {required int rotation, required bool mirror}) {
    final p = image.planes;
    if (image.format.group == ImageFormatGroup.bgra8888 || p.length == 1) {
      return CameraFrame.bgra(
        rawWidth: image.width,
        rawHeight: image.height,
        bytes: p[0].bytes,
        rowStride: p[0].bytesPerRow,
        rotation: rotation,
        mirror: mirror,
      );
    }
    return CameraFrame.yuv420(
      rawWidth: image.width,
      rawHeight: image.height,
      y: p[0].bytes,
      u: p[1].bytes,
      v: p[2].bytes,
      yRowStride: p[0].bytesPerRow,
      uvRowStride: p[1].bytesPerRow,
      uvPixelStride: p[1].bytesPerPixel ?? 1,
      rotation: rotation,
      mirror: mirror,
    );
  }

  /// Size of the image as the sensor gave it.
  final int rawWidth, rawHeight;

  /// Clockwise degrees: 0, 90, 180 or 270.
  final int rotation;
  final bool mirror;

  final Uint8List? _y, _u, _v, _bgra;
  final int _yRow, _uvRow, _uvPixel, _bgraRow;

  void _checkRotation() {
    if (rotation % 90 != 0) throw ArgumentError('rotation must be 0/90/180/270');
  }

  bool get _swap => rotation % 180 != 0;

  /// Size after rotating to upright (this is FrameResult.width / height).
  int get width => _swap ? rawHeight : rawWidth;
  int get height => _swap ? rawWidth : rawHeight;

  /// Upright (and mirrored) point -> raw sensor point. Continuous coordinates.
  Offset toRaw(double x, double y) {
    if (mirror) x = width - x;
    switch ((rotation % 360 + 360) % 360) {
      case 90:
        return Offset(y, rawHeight - x);
      case 180:
        return Offset(rawWidth - x, rawHeight - y);
      case 270:
        return Offset(rawWidth - y, x);
      default:
        return Offset(x, y);
    }
  }

  /// RGB (0..255) at an upright point, bilinear. Outside the frame -> null.
  /// Writes into [rgb] (3 values).
  bool sampleRgb(double x, double y, Float64List rgb) {
    final raw = toRaw(x, y);
    final rx = raw.dx - 0.5, ry = raw.dy - 0.5;
    if (rx < -0.5 || ry < -0.5 || rx > rawWidth - 0.5 || ry > rawHeight - 0.5) return false;
    final x0 = rx.floor().clamp(0, rawWidth - 1), y0 = ry.floor().clamp(0, rawHeight - 1);
    final x1 = math.min(x0 + 1, rawWidth - 1), y1 = math.min(y0 + 1, rawHeight - 1);
    final fx = (rx - x0).clamp(0.0, 1.0), fy = (ry - y0).clamp(0.0, 1.0);

    if (_bgra != null) {
      final b = _bgra;
      for (var c = 0; c < 3; c++) {
        // BGRA -> R is byte 2, G byte 1, B byte 0
        final o = 2 - c;
        final p00 = b[y0 * _bgraRow + x0 * 4 + o], p10 = b[y0 * _bgraRow + x1 * 4 + o];
        final p01 = b[y1 * _bgraRow + x0 * 4 + o], p11 = b[y1 * _bgraRow + x1 * 4 + o];
        rgb[c] = (p00 * (1 - fx) + p10 * fx) * (1 - fy) + (p01 * (1 - fx) + p11 * fx) * fy;
      }
      return true;
    }

    final yp = _y!;
    final yy = (yp[y0 * _yRow + x0] * (1 - fx) + yp[y0 * _yRow + x1] * fx) * (1 - fy) +
        (yp[y1 * _yRow + x0] * (1 - fx) + yp[y1 * _yRow + x1] * fx) * fy;
    // Chroma is half size: nearest is enough.
    final cx = (rx + 0.5).toInt().clamp(0, rawWidth - 1) >> 1;
    final cy = (ry + 0.5).toInt().clamp(0, rawHeight - 1) >> 1;
    final ci = cy * _uvRow + cx * _uvPixel;
    final u = (ci < _u!.length ? _u[ci] : 128) - 128.0;
    final v = (ci < _v!.length ? _v[ci] : 128) - 128.0;
    // BT.601 full range (JFIF), what Android cameras give.
    rgb[0] = (yy + 1.402 * v).clamp(0.0, 255.0);
    rgb[1] = (yy - 0.344136 * u - 0.714136 * v).clamp(0.0, 255.0);
    rgb[2] = (yy + 1.772 * u).clamp(0.0, 255.0);
    return true;
  }

  /// Fills a [size] x [size] x 3 float tensor (channels last). Tensor pixel
  /// (i, j) shows frame point [map](i + 0.5, j + 0.5). Values go from 0..255
  /// to [lo]..[hi]. Outside the frame = black.
  void fillTensor(Float32List out, int size, Affine map, {double lo = 0, double hi = 1}) {
    final rgb = Float64List(3);
    final k = (hi - lo) / 255.0;
    var o = 0;
    for (var j = 0; j < size; j++) {
      final ty = j + 0.5;
      for (var i = 0; i < size; i++) {
        final tx = i + 0.5;
        final fx = map.a * tx + map.b * ty + map.c;
        final fy = map.d * tx + map.e * ty + map.f;
        if (sampleRgb(fx, fy, rgb)) {
          out[o] = lo + rgb[0] * k;
          out[o + 1] = lo + rgb[1] * k;
          out[o + 2] = lo + rgb[2] * k;
        } else {
          out[o] = lo;
          out[o + 1] = lo;
          out[o + 2] = lo;
        }
        o += 3;
      }
    }
  }
}
