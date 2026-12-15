// camera_frames.dart: rotation, mirror, YUV/BGRA colors, tensor filling.
// (The full check on a real photo against MediaPipe is tool/face_check_test.dart.)
import 'dart:typed_data';

import 'package:ai_engine/src/camera_frames.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 4x2 raw BGRA image where pixel (x, y) has red = 10*x + y.
CameraFrame bgra({int rotation = 0, bool mirror = false}) {
  const w = 4, h = 2;
  final b = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      b[(y * w + x) * 4 + 2] = 10 * x + y; // R
      b[(y * w + x) * 4 + 3] = 255;
    }
  }
  return CameraFrame.bgra(
      rawWidth: w, rawHeight: h, bytes: b, rowStride: w * 4, rotation: rotation, mirror: mirror);
}

/// Red value at the CENTER of upright pixel (x, y).
double red(CameraFrame f, int x, int y) {
  final rgb = Float64List(3);
  expect(f.sampleRgb(x + 0.5, y + 0.5, rgb), isTrue);
  return rgb[0];
}

void main() {
  test('no rotation: same pixels', () {
    final f = bgra();
    expect([f.width, f.height], [4, 2]);
    expect(red(f, 0, 0), 0);
    expect(red(f, 3, 1), 31);
  });

  test('90 deg clockwise: raw top-left goes to the top-right', () {
    final f = bgra(rotation: 90);
    expect([f.width, f.height], [2, 4]);
    expect(red(f, 1, 0), 0); // raw (0,0)
    expect(red(f, 0, 0), 1); // raw (0,1)
    expect(red(f, 1, 3), 30); // raw (3,0)
  });

  test('270 deg clockwise (Android front camera): raw top-left goes to the bottom-left', () {
    final f = bgra(rotation: 270);
    expect(red(f, 0, 3), 0); // raw (0,0)
    expect(red(f, 0, 0), 30); // raw (3,0)
    expect(red(f, 1, 3), 1); // raw (0,1)
  });

  test('180 deg', () {
    final f = bgra(rotation: 180);
    expect(red(f, 3, 1), 0);
    expect(red(f, 0, 0), 31);
  });

  test('mirror flips left and right after turning', () {
    final f = bgra(rotation: 270, mirror: true);
    expect(red(f, 1, 3), 0); // was at (0,3) before the mirror
    expect(red(f, 1, 0), 30);
  });

  test('outside the frame -> no sample (black in the tensor)', () {
    expect(bgra().sampleRgb(-3, 0.5, Float64List(3)), isFalse);
  });

  test('YUV420: gray and pure colors (BT.601 full range)', () {
    CameraFrame yuv(int y, int u, int v, {int pixelStride = 1}) => CameraFrame.yuv420(
          rawWidth: 2,
          rawHeight: 2,
          y: Uint8List.fromList([y, y, y, y]),
          u: Uint8List.fromList(List.filled(pixelStride, u)),
          v: Uint8List.fromList(List.filled(pixelStride, v)),
          yRowStride: 2,
          uvRowStride: pixelStride,
          uvPixelStride: pixelStride,
        );
    final rgb = Float64List(3);
    yuv(128, 128, 128).sampleRgb(1, 1, rgb);
    expect(rgb, [128, 128, 128]);
    yuv(76, 85, 255).sampleRgb(1, 1, rgb); // red in JFIF YUV
    expect(rgb[0], greaterThan(250));
    expect(rgb[1], lessThan(5));
    expect(rgb[2], lessThan(5));
    yuv(76, 85, 255, pixelStride: 2).sampleRgb(1, 1, rgb); // NV21-style interleaved chroma
    expect(rgb[0], greaterThan(250));
  });

  test('fillTensor: values scaled to lo..hi, black outside', () {
    final f = bgra();
    final t = Float32List(8 * 8 * 3);
    // Letterbox: the 4x2 image fills the top..bottom middle of an 8x8 tensor.
    f.fillTensor(t, 8, Affine.letterbox(4, 2, 8), lo: -1, hi: 1);
    expect(t[0], -1); // top-left of the tensor is a black bar
    const mid = (4 * 8 + 0) * 3; // row 4, column 0: inside the image
    expect(t[mid], closeTo(-1 + 2 * 0 / 255, 0.05)); // red ~ 0..1 at the left edge
  });

  test('rotated crop: tensor center = ROI center, turned axes', () {
    final m = Affine.rotatedCrop(const Offset(100, 50), 40, 1.5707963267948966, 4);
    final c = m.apply(2, 2);
    expect(c.dx, closeTo(100, 1e-9));
    expect(c.dy, closeTo(50, 1e-9));
    final right = m.apply(4, 2); // the tensor's right edge
    expect(right.dx, closeTo(100, 1e-9));
    expect(right.dy, closeTo(70, 1e-9)); // turned 90 deg: points down
  });
}
