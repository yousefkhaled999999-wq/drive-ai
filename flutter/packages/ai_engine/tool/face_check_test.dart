// Checks the Dart face pipeline (camera_frames + face_landmarker) on a real
// photo against MediaPipe, without a phone. Python runs the .tflite files
// (tflite_flutter cannot run in `flutter test` on a PC); everything else is
// the real Dart code: tensor filling, rotation, mirror, YUV, BlazeFace
// decoding, NMS, ROI, mapping the 468 points back.
//
// Run:  cd packages/ai_engine && flutter test tool/face_check_test.dart
// Needs Python with numpy, opencv-python, mediapipe, ai-edge-litert, matplotlib.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ai_engine/src/camera_frames.dart';
import 'package:ai_engine/src/face_landmarker.dart';
import 'package:flutter_test/flutter_test.dart';

final _dir = Directory.systemTemp.createTempSync('face_check').path;
const _py = 'python';

Float32List _runModel(String model, Float32List input, int output) {
  final inPath = '$_dir/in.f32';
  File(inPath).writeAsBytesSync(input.buffer.asUint8List());
  final r = Process.runSync(_py, ['tool/face_check.py', 'run', 'assets/models/$model', inPath, '$_dir/out']);
  if (r.exitCode != 0) throw Exception(r.stderr);
  return File('$_dir/out$output.f32').readAsBytesSync().buffer.asFloat32List();
}

/// The Dart pipeline, with Python only for model.invoke().
List<Offset>? pipeline(CameraFrame frame, {int trackingRounds = 2}) {
  final toFrame = Affine.letterbox(frame.width, frame.height, detectorSize);
  final det = Float32List(detectorSize * detectorSize * 3);
  frame.fillTensor(det, detectorSize, toFrame, lo: -1, hi: 1);
  final faces = weightedNms(decodeBlazeFace(
      _runModel('face_detection_short_range.tflite', det, 0),
      _runModel('face_detection_short_range.tflite', det, 1),
      blazeFaceAnchors()));
  if (faces.isEmpty) return null;
  var roi = roiFromDetection(faces.first.mapped(toFrame));

  List<Offset>? points;
  // First pass from BlazeFace, then the tracking ROI from the points (like
  // the next frames on the phone).
  for (var round = 0; round < trackingRounds; round++) {
    final lm = Float32List(landmarkSize * landmarkSize * 3);
    frame.fillTensor(lm, landmarkSize, roi.toFrame, lo: 0, hi: 1);
    final raw = _runModel('face_landmark.tflite', lm, 0);
    final score = 1 / (1 + math.exp(-_runModel('face_landmark.tflite', lm, 1)[0]));
    expect(score, greaterThan(0.5), reason: 'face score');
    points = landmarksToFrame(raw, roi);
    roi = roiFromLandmarks(points);
  }
  return points;
}

({double mean, double max}) _error(List<Offset> got, List expected) {
  var sum = 0.0, worst = 0.0;
  for (var i = 0; i < 468; i++) {
    final e = expected[i] as List;
    final d = (got[i] - Offset((e[0] as num).toDouble(), (e[1] as num).toDouble())).distance;
    sum += d;
    worst = math.max(worst, d);
  }
  return (mean: sum / 468, max: worst);
}

double _ear(List<Offset> p, List<int> ids) {
  double d(int a, int b) => (p[ids[a]] - p[ids[b]]).distance;
  return (d(1, 5) + d(2, 4)) / (2 * d(0, 3));
}

List<Offset> _pts(List raw) =>
    [for (final e in raw) Offset(((e as List)[0] as num).toDouble(), (e[1] as num).toDouble())];

void main() {
  late Map<String, dynamic> expected;
  late int w, h, rw, rh;

  setUpAll(() {
    final r = Process.runSync(_py, ['tool/face_check.py', 'prepare', _dir]);
    if (r.exitCode != 0) throw Exception(r.stderr);
    expected = jsonDecode(File('$_dir/expected.json').readAsStringSync());
    w = expected['width'];
    h = expected['height'];
    rw = expected['raw_width'];
    rh = expected['raw_height'];
  });

  void report(String name, List<Offset> got) {
    final plain = _error(got, expected['plain']);
    final refined = _error(got, expected['refined']);
    const left = [362, 385, 387, 263, 373, 380], right = [33, 160, 158, 133, 153, 144];
    final earDart = (_ear(got, left) + _ear(got, right)) / 2;
    final ref = _pts(expected['refined']);
    final earPy = (_ear(ref, left) + _ear(ref, right)) / 2;
    print('$name: vs MediaPipe mean ${plain.mean.toStringAsFixed(2)} px, '
        'max ${plain.max.toStringAsFixed(2)} px (face ${w}x$h) | '
        'vs Python refine_landmarks=True mean ${refined.mean.toStringAsFixed(2)} px | '
        'EAR Dart ${earDart.toStringAsFixed(4)} vs Python ${earPy.toStringAsFixed(4)}');
    expect(plain.mean, lessThan(3.0));
  }

  test('upright BGRA frame (iOS layout)', () {
    final bytes = File('$_dir/frame.bgra').readAsBytesSync();
    final frame = CameraFrame.bgra(rawWidth: w, rawHeight: h, bytes: bytes, rowStride: w * 4);
    final got = pipeline(frame);
    expect(got, isNotNull);
    report('BGRA', got!);
  });

  test('front camera YUV420: turned 270 deg + mirrored (Android layout)', () {
    final yuv = File('$_dir/frame.i420').readAsBytesSync();
    final ySize = rw * rh, cSize = (rw ~/ 2) * (rh ~/ 2);
    final frame = CameraFrame.yuv420(
      rawWidth: rw,
      rawHeight: rh,
      y: Uint8List.sublistView(yuv, 0, ySize),
      u: Uint8List.sublistView(yuv, ySize, ySize + cSize),
      v: Uint8List.sublistView(yuv, ySize + cSize, ySize + 2 * cSize),
      yRowStride: rw,
      uvRowStride: rw ~/ 2,
      uvPixelStride: 1,
      rotation: 270,
      mirror: true,
    );
    expect(frame.width, w);
    expect(frame.height, h);
    final got = pipeline(frame);
    expect(got, isNotNull);
    report('YUV 270 + mirror', got!);
  });
}
