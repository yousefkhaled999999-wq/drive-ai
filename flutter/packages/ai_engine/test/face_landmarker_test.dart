// The plain-Dart parts of face_landmarker.dart (no tflite needed).
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:ai_engine/src/face_landmarker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('BlazeFace short-range has 896 anchors on 16x16 and 8x8 grids', () {
    final a = blazeFaceAnchors();
    expect(a, hasLength(896));
    expect(a[0], const Offset(0.5 / 16, 0.5 / 16));
    expect(a[1], a[0]); // 2 anchors per cell
    expect(a[2], const Offset(1.5 / 16, 0.5 / 16));
    expect(a[512], const Offset(0.5 / 8, 0.5 / 8)); // first 8x8 anchor
    expect(a[517], a[512]); // 6 anchors per cell
    expect(a.last, const Offset(7.5 / 8, 7.5 / 8));
  });

  test('decoding: offsets are pixels of the 128 input, around the anchor', () {
    final anchors = blazeFaceAnchors();
    final reg = Float32List(896 * 16), scores = Float32List(896)..fillRange(0, 896, -10);
    const i = 600;
    scores[i] = 3; // sigmoid(3) = 0.95
    reg.setAll(i * 16, [6, -4, 40, 50, 1, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
    final d = decodeBlazeFace(reg, scores, anchors);
    expect(d, hasLength(1));
    final cx = anchors[i].dx * 128 + 6, cy = anchors[i].dy * 128 - 4;
    expect(d.single.box.center.dx, closeTo(cx, 1e-4));
    expect(d.single.box.center.dy, closeTo(cy, 1e-4));
    expect(d.single.box.width, closeTo(40, 1e-4));
    expect(d.single.keypoints[0].dx, closeTo(anchors[i].dx * 128 + 1, 1e-4));
    expect(d.single.score, closeTo(0.9526, 1e-3));
  });

  test('weighted NMS merges overlapping faces, keeps separate ones', () {
    final kps = List.filled(6, Offset.zero);
    final out = weightedNms([
      FaceDetection(const Rect.fromLTRB(0, 0, 10, 10), kps, 0.9),
      FaceDetection(const Rect.fromLTRB(1, 1, 11, 11), kps, 0.6),
      FaceDetection(const Rect.fromLTRB(50, 50, 60, 60), kps, 0.7),
    ]);
    expect(out, hasLength(2));
    expect(out.first.score, 0.9);
    expect(out.first.box.left, closeTo(0.4, 1e-9)); // (0*0.9 + 1*0.6) / 1.5
  });

  test('ROI: eyes level -> no rotation; square, 1.5x the long side', () {
    final roi = roiFromBox(const Rect.fromLTRB(10, 20, 50, 100), 0);
    expect(roi.size, 120);
    expect(roi.center, const Offset(30, 60));
    final kps = [const Offset(10, 10), const Offset(30, 10), ...List.filled(4, Offset.zero)];
    expect(roiFromDetection(FaceDetection(const Rect.fromLTRB(0, 0, 40, 40), kps, 1)).rotation,
        closeTo(0, 1e-12));
  });

  test('ROI: head tilted 30 deg -> ROI turned 30 deg', () {
    const a = 30 * math.pi / 180;
    final kps = [Offset.zero, Offset(math.cos(a) * 20, math.sin(a) * 20), ...List.filled(4, Offset.zero)];
    final roi = roiFromDetection(FaceDetection(const Rect.fromLTRB(0, 0, 40, 40), kps, 1));
    expect(roi.rotation, closeTo(a, 1e-9));
  });

  test('landmarks: crop center maps to the ROI center, through the rotation', () {
    const roi = FaceRoi(Offset(200, 300), 192, math.pi / 2);
    final raw = Float32List(468 * 3);
    raw[0] = 96;
    raw[1] = 96; // point 0 at the crop center
    raw[3] = 192;
    raw[4] = 96; // point 1 at the crop's right edge
    final pts = landmarksToFrame(raw, roi);
    expect(pts[0].dx, closeTo(200, 1e-6));
    expect(pts[0].dy, closeTo(300, 1e-6));
    expect(pts[1].dx, closeTo(200, 1e-6));
    expect(pts[1].dy, closeTo(396, 1e-6)); // turned 90 deg: right edge -> down
  });

  test('tracking ROI from the points follows the face', () {
    final pts = List<Offset>.generate(468, (i) => Offset(100 + (i % 20) * 3.0, 200 + (i ~/ 20) * 4.0));
    pts[33] = const Offset(110, 230);
    pts[263] = const Offset(150, 230);
    final roi = roiFromLandmarks(pts);
    expect(roi.rotation, closeTo(0, 1e-12));
    expect(roi.center.dx, closeTo(100 + 57 / 2, 1e-9));
    expect(roi.size, closeTo(math.max(57, 92) * 1.5, 1e-9));
  });
}
