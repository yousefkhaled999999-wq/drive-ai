// The face: MediaPipe's own models, so the 468 points are the same as in
// Python's mp.solutions.face_mesh (ON_DEVICE_ENGINE.md part 6).
//
//   1. BlazeFace short-range (128x128, -1..1): only on the first frame or
//      when the face is lost. 896 anchors -> sigmoid -> weighted NMS ->
//      face box + 6 key points.
//   2. ROI: square, 1.5x the face, turned by the angle of the eyes.
//   3. face_landmark (192x192 crop, 0..1): 468 x (x, y, z) + face score.
//   4. Tracking: the next ROI comes from this frame's points (eye corners
//      33 -> 263), so BlazeFace is not needed while the face stays.
//      Face score < 0.5 = face lost -> BlazeFace again on the next frame.
//
// The math (anchors, decoding, NMS, ROI) is plain Dart and tested in
// test/face_landmarker_test.dart. Only FaceLandmarker touches tflite.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:tflite_flutter/tflite_flutter.dart';

import 'camera_frames.dart';

const String faceDetectorAsset = 'packages/ai_engine/assets/models/face_detection_short_range.tflite';
const String faceLandmarkAsset = 'packages/ai_engine/assets/models/face_landmark.tflite';

const int detectorSize = 128;
const int landmarkSize = 192;
const int landmarkCount = 468;

// ---------------------------------------------------------------------------
// BlazeFace anchors + decoding (MediaPipe face_detection_short_range.pbtxt)
// ---------------------------------------------------------------------------

/// Anchor centers (0..1) of face_detection_short_range: strides 8, 16, 16, 16,
/// 2 anchors per layer, fixed size. 16*16*2 + 8*8*6 = 896.
List<Offset> blazeFaceAnchors() {
  const strides = [8, 16, 16, 16];
  final anchors = <Offset>[];
  var layer = 0;
  while (layer < strides.length) {
    // Layers with the same stride share one feature map.
    var perCell = 0;
    var last = layer;
    while (last < strides.length && strides[last] == strides[layer]) {
      perCell += 2; // aspect ratio 1.0 + the interpolated scale
      last++;
    }
    final fm = (detectorSize / strides[layer]).ceil();
    for (var y = 0; y < fm; y++) {
      for (var x = 0; x < fm; x++) {
        for (var k = 0; k < perCell; k++) {
          anchors.add(Offset((x + 0.5) / fm, (y + 0.5) / fm));
        }
      }
    }
    layer = last;
  }
  return anchors;
}

/// One face from BlazeFace, in TENSOR pixels (0..128) until mapped.
class FaceDetection {
  const FaceDetection(this.box, this.keypoints, this.score);

  final Rect box;

  /// 6 points: right eye, left eye, nose, mouth, right ear, left ear.
  final List<Offset> keypoints;
  final double score;

  FaceDetection mapped(Affine m) {
    final corners = [
      m.apply(box.left, box.top),
      m.apply(box.right, box.top),
      m.apply(box.left, box.bottom),
      m.apply(box.right, box.bottom),
    ];
    return FaceDetection(
      Rect.fromLTRB(
        corners.map((p) => p.dx).reduce(math.min),
        corners.map((p) => p.dy).reduce(math.min),
        corners.map((p) => p.dx).reduce(math.max),
        corners.map((p) => p.dy).reduce(math.max),
      ),
      [for (final k in keypoints) m.apply(k.dx, k.dy)],
      score,
    );
  }
}

double _sigmoid(double x) => 1 / (1 + math.exp(-x.clamp(-100.0, 100.0)));

/// BlazeFace outputs -> faces (score >= [minScore]) in tensor pixels.
/// [regressors]: 896 x 16, [scores]: 896 raw logits.
List<FaceDetection> decodeBlazeFace(Float32List regressors, Float32List scores, List<Offset> anchors,
    {double minScore = 0.5}) {
  final out = <FaceDetection>[];
  const s = 128.0; // detectorSize
  for (var i = 0; i < anchors.length; i++) {
    final score = _sigmoid(scores[i]);
    if (score < minScore) continue;
    final r = i * 16;
    final a = anchors[i];
    final cx = regressors[r] / s + a.dx;
    final cy = regressors[r + 1] / s + a.dy;
    final w = regressors[r + 2] / s;
    final h = regressors[r + 3] / s;
    final kps = [
      for (var k = 0; k < 6; k++)
        Offset((regressors[r + 4 + 2 * k] / s + a.dx) * s, (regressors[r + 5 + 2 * k] / s + a.dy) * s)
    ];
    out.add(FaceDetection(
        Rect.fromLTRB((cx - w / 2) * s, (cy - h / 2) * s, (cx + w / 2) * s, (cy + h / 2) * s),
        kps,
        score));
  }
  return out;
}

double _iou(Rect a, Rect b) {
  final i = a.intersect(b);
  if (i.width <= 0 || i.height <= 0) return 0;
  final inter = i.width * i.height;
  return inter / (a.width * a.height + b.width * b.height - inter);
}

/// MediaPipe's WEIGHTED non-max suppression (IoU 0.3): overlapping faces are
/// averaged, weighted by score.
List<FaceDetection> weightedNms(List<FaceDetection> dets, {double iou = 0.3}) {
  final left = [...dets]..sort((a, b) => b.score.compareTo(a.score));
  final out = <FaceDetection>[];
  while (left.isNotEmpty) {
    final top = left.first;
    final group = left.where((d) => _iou(top.box, d.box) > iou).toList();
    left.removeWhere(group.contains);
    if (group.isEmpty) {
      left.remove(top);
      group.add(top);
    }
    var total = 0.0, l = 0.0, t = 0.0, r = 0.0, b = 0.0;
    final kx = List<double>.filled(6, 0), ky = List<double>.filled(6, 0);
    for (final d in group) {
      total += d.score;
      l += d.box.left * d.score;
      t += d.box.top * d.score;
      r += d.box.right * d.score;
      b += d.box.bottom * d.score;
      for (var k = 0; k < 6; k++) {
        kx[k] += d.keypoints[k].dx * d.score;
        ky[k] += d.keypoints[k].dy * d.score;
      }
    }
    out.add(FaceDetection(Rect.fromLTRB(l / total, t / total, r / total, b / total),
        [for (var k = 0; k < 6; k++) Offset(kx[k] / total, ky[k] / total)], top.score));
  }
  return out;
}

// ---------------------------------------------------------------------------
// ROI
// ---------------------------------------------------------------------------

/// A square part of the frame, turned by [rotation] radians (frame pixels).
class FaceRoi {
  const FaceRoi(this.center, this.size, this.rotation);
  final Offset center;
  final double size;
  final double rotation;

  Affine get toFrame => Affine.rotatedCrop(center, size, rotation, landmarkSize);
}

/// MediaPipe: angle so that the line [from] -> [to] becomes horizontal.
double _rotationOf(Offset from, Offset to) {
  final a = -math.atan2(-(to.dy - from.dy), to.dx - from.dx);
  return a - 2 * math.pi * ((a + math.pi) / (2 * math.pi)).floor();
}

/// ROI from a box + rotation: square on the long side, 1.5x bigger.
FaceRoi roiFromBox(Rect box, double rotation, {double scale = 1.5}) =>
    FaceRoi(box.center, math.max(box.width, box.height) * scale, rotation);

/// ROI from BlazeFace (frame pixels): the eyes (key points 0, 1) give the angle.
FaceRoi roiFromDetection(FaceDetection d) =>
    roiFromBox(d.box, _rotationOf(d.keypoints[0], d.keypoints[1]));

/// ROI for the NEXT frame from this frame's 468 points, like MediaPipe's
/// face_landmark_landmarks_to_roi: the box around all the points, turned by
/// the angle of the eye corners 33 -> 263, square, 1.5x.
FaceRoi roiFromLandmarks(List<Offset> pts) {
  var minX = double.infinity, minY = double.infinity;
  var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
  for (final p in pts) {
    minX = math.min(minX, p.dx);
    maxX = math.max(maxX, p.dx);
    minY = math.min(minY, p.dy);
    maxY = math.max(maxY, p.dy);
  }
  return roiFromBox(Rect.fromLTRB(minX, minY, maxX, maxY), _rotationOf(pts[33], pts[263]));
}

/// face_landmark output (468 x 3, crop pixels) -> frame pixels.
List<Offset> landmarksToFrame(Float32List raw, FaceRoi roi) {
  final m = roi.toFrame;
  return [
    for (var i = 0; i < landmarkCount; i++) m.apply(raw[i * 3], raw[i * 3 + 1])
  ];
}

// ---------------------------------------------------------------------------
// The models
// ---------------------------------------------------------------------------

class FaceLandmarkResult {
  const FaceLandmarkResult(this.landmarks, this.score, this.roi);

  /// 468 points in pixels of the upright frame.
  final List<Offset> landmarks;
  final double score;
  final FaceRoi roi;
}

/// How the models run. Compare them on the phone (debug screen).
enum ModelRunner { cpu, gpu }

InterpreterOptions modelOptions(ModelRunner runner, {int threads = 4}) {
  final o = InterpreterOptions()..threads = threads;
  if (runner == ModelRunner.gpu) {
    // Android: GpuDelegateV2. iOS: Metal.
    o.addDelegate(GpuDelegateV2());
  }
  return o;
}

class FaceLandmarker {
  FaceLandmarker._(this._detector, this._landmark);

  static Future<FaceLandmarker> create({ModelRunner runner = ModelRunner.cpu}) async {
    final det = await Interpreter.fromAsset(faceDetectorAsset, options: modelOptions(runner));
    final lm = await Interpreter.fromAsset(faceLandmarkAsset, options: modelOptions(runner));
    det.allocateTensors();
    lm.allocateTensors();
    return FaceLandmarker._(det, lm);
  }

  final Interpreter _detector;
  final Interpreter _landmark;
  final List<Offset> _anchors = blazeFaceAnchors();
  final Float32List _detInput = Float32List(detectorSize * detectorSize * 3);
  final Float32List _lmInput = Float32List(landmarkSize * landmarkSize * 3);

  /// ROI to use on the next frame (tracking). null = run BlazeFace.
  FaceRoi? _roi;

  /// Below this face score the face is lost.
  double minFaceScore = 0.5;

  // ---- timings of the last frame (ms), for the debug screen ----
  double lastDetectorMs = 0, lastLandmarkMs = 0, lastPrepareMs = 0;
  bool lastRanDetector = false;

  /// The face in [frame], or null. Runs BlazeFace only when there is no
  /// face being tracked.
  FaceLandmarkResult? process(CameraFrame frame) {
    lastRanDetector = false;
    lastDetectorMs = 0;
    lastPrepareMs = 0;
    var roi = _roi;
    if (roi == null) {
      roi = _detect(frame);
      lastRanDetector = true;
      if (roi == null) return null;
    }

    final sw = Stopwatch()..start();
    frame.fillTensor(_lmInput, landmarkSize, roi.toFrame, lo: 0, hi: 1);
    lastPrepareMs += sw.elapsedMicroseconds / 1000;
    sw.reset();
    _landmark.getInputTensor(0).data = _lmInput.buffer.asUint8List();
    _landmark.invoke();
    lastLandmarkMs = sw.elapsedMicroseconds / 1000;

    final raw = _floats(_landmark.getOutputTensor(0));
    final score = _sigmoid(_floats(_landmark.getOutputTensor(1))[0]);
    if (score < minFaceScore) {
      _roi = null; // lost: BlazeFace again next frame
      return null;
    }
    final points = landmarksToFrame(raw, roi);
    _roi = roiFromLandmarks(points);
    return FaceLandmarkResult(points, score, roi);
  }

  FaceRoi? _detect(CameraFrame frame) {
    final sw = Stopwatch()..start();
    final toFrame = Affine.letterbox(frame.width, frame.height, detectorSize);
    frame.fillTensor(_detInput, detectorSize, toFrame, lo: -1, hi: 1);
    lastPrepareMs += sw.elapsedMicroseconds / 1000;
    sw.reset();
    _detector.getInputTensor(0).data = _detInput.buffer.asUint8List();
    _detector.invoke();
    lastDetectorMs = sw.elapsedMicroseconds / 1000;

    // Output order of this model: 0 = regressors (896x16), 1 = scores (896x1).
    final faces = weightedNms(decodeBlazeFace(
        _floats(_detector.getOutputTensor(0)), _floats(_detector.getOutputTensor(1)), _anchors));
    if (faces.isEmpty) return null;
    return roiFromDetection(faces.first.mapped(toFrame));
  }

  /// Forget the tracked face (e.g. the camera was switched).
  void reset() => _roi = null;

  void close() {
    _detector.close();
    _landmark.close();
  }
}

Float32List _floats(Tensor t) {
  final d = t.data;
  return d.buffer.asFloat32List(d.offsetInBytes, d.lengthInBytes ~/ 4);
}
