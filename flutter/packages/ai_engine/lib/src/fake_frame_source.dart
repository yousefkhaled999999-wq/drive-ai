// FakeFrameSource: scripted scenarios instead of the camera (person 2).
//
// Lets GuardBrain, the tests and the screens run with no camera and no
// models: "eyes open 3 s, then closed 3 s", "phone 4 s", and so on.
// The face is a real set of 468 points, built so that the SAME code as the
// camera path (bothEyesAspectRatio, mouthAspectRatioOf, headPoseOf,
// checkPosition) reads back the EAR, MAR, pitch and roll of the scenario.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

import 'frame_result.dart';
import 'frame_source.dart';
import 'head_pose.dart' show modelPoints3d;
import 'measurements.dart';

/// One stretch of a scenario: what the fake driver does for [seconds].
@immutable
class FakeSegment {
  const FakeSegment(
    this.seconds, {
    this.ear = openEar,
    this.mar = closedMouth,
    this.pitch = 0.0,
    this.yaw = 0.0,
    this.roll = 0.0,
    this.face = true,
    this.phone = 0.0,
    this.distance = 1.0,
  });

  /// Normal driving.
  const FakeSegment.normal(double seconds) : this(seconds);

  /// Eyes closed (EAR well below the calibrated threshold).
  const FakeSegment.eyesClosed(double seconds) : this(seconds, ear: closedEar);

  /// Head fallen forward (pitch 30 deg, the head-down rule is 20 deg).
  const FakeSegment.headDown(double seconds) : this(seconds, pitch: 30.0);

  /// Mouth wide open.
  const FakeSegment.yawn(double seconds) : this(seconds, mar: yawnMar);

  /// Phone in hand (score 0.9, the threshold is 0.30).
  const FakeSegment.phone(double seconds) : this(seconds, phone: 0.9);

  /// No face in the frame.
  const FakeSegment.noFace(double seconds) : this(seconds, face: false);

  static const double openEar = 0.30;
  static const double closedEar = 0.10;
  static const double closedMouth = 0.05;
  static const double yawnMar = 0.75;

  final double seconds;
  final double ear, mar;

  /// Degrees, the same numbers headPoseOf() returns.
  final double pitch, yaw, roll;
  final bool face;

  /// Phone model score, 0..1.
  final double phone;

  /// 1 = normal distance. 2 = twice as far (face half as wide: "Move closer").
  final double distance;
}

/// A named list of segments.
@immutable
class FakeScenario {
  const FakeScenario(this.name, this.segments);

  final String name;
  final List<FakeSegment> segments;

  double get seconds => segments.fold(0.0, (sum, s) => sum + s.seconds);

  /// All frames of the scenario, [fps] per second, starting at engine time
  /// [t0]. The phone model "runs" on every [phoneEveryN]-th frame only
  /// (phoneScore is null on the others), like the real camera path.
  Iterable<FrameResult> frames({
    int fps = 30,
    double t0 = 0.0,
    int width = 480,
    int height = 720,
    int phoneEveryN = 2,
  }) sync* {
    var i = 0;
    for (final seg in segments) {
      final n = (seg.seconds * fps).round();
      final landmarks = seg.face
          ? fakeLandmarks(
              ear: seg.ear,
              mar: seg.mar,
              pitch: seg.pitch,
              yaw: seg.yaw,
              roll: seg.roll,
              distance: seg.distance,
              width: width,
              height: height,
            )
          : null;
      for (var k = 0; k < n; k++, i++) {
        final phoneRuns = i % phoneEveryN == 0;
        yield FrameResult(
          t: t0 + i / fps,
          width: width,
          height: height,
          landmarks: landmarks,
          phoneScore: phoneRuns ? seg.phone : null,
          phoneBox: phoneRuns && seg.phone >= 0.3 ? _phoneBox(width, height) : null,
        );
      }
    }
  }

  static Rect _phoneBox(int w, int h) =>
      Rect.fromLTWH(w * 0.60, h * 0.62, w * 0.25, h * 0.28);

  // ---------------------------------------------------------------------------
  // The scenarios of TEAM_SPLIT.md Phase 2 (each starts and ends with normal
  // driving, so every episode finishes and is logged as an event).
  // ---------------------------------------------------------------------------

  /// First-time calibration: too far away, then no face, then 6 s in position.
  static const calibration = FakeScenario('calibration', [
    FakeSegment(1.5, distance: 2.0), // "Move closer to the camera"
    FakeSegment.noFace(0.5),
    FakeSegment(1.0, pitch: 18.0), // "Raise your head"
    FakeSegment.normal(6.0),
  ]);

  /// Eyes closed 3 s: WARNING at 1 s, DROWSY + beep at 2 s, one EYE_CLOSURE.
  static const eyesClosed = FakeScenario('eyes closed', [
    FakeSegment.normal(3.0),
    FakeSegment.eyesClosed(3.0),
    FakeSegment.normal(3.0),
  ]);

  /// Head down 3.5 s: WARNING at 1.5 s, DROWSY at 2.5 s, one HEAD_NOD (down).
  static const headDown = FakeScenario('head down', [
    FakeSegment.normal(3.0),
    FakeSegment.headDown(3.5),
    FakeSegment.normal(3.0),
  ]);

  /// 3 yawns of 1.5 s: 3 YAWN events and "3 yawns in 5 min" (WARNING).
  static const threeYawns = FakeScenario('3 yawns', [
    FakeSegment.normal(3.0),
    FakeSegment.yawn(1.5),
    FakeSegment.normal(4.0),
    FakeSegment.yawn(1.5),
    FakeSegment.normal(4.0),
    FakeSegment.yawn(1.5),
    FakeSegment.normal(4.0),
  ]);

  /// Phone 4 s: WARNING at 1 s, PHONE + beep at 3 s, one PHONE_USE.
  static const phone = FakeScenario('phone', [
    FakeSegment.normal(3.0),
    FakeSegment.phone(4.0),
    FakeSegment.normal(3.0),
  ]);

  /// Face out of the camera 6 s while driving normally: WARNING at 2 s,
  /// DROWSY + beep at 5 s. Not an event (Python logs none for this).
  static const faceOut = FakeScenario('face out of view', [
    FakeSegment.normal(3.0),
    FakeSegment.noFace(6.0),
    FakeSegment.normal(3.0),
  ]);

  /// A short trip with 3 events: eyes closed twice, phone once.
  static const shortTrip = FakeScenario('short trip', [
    FakeSegment.normal(4.0),
    FakeSegment.eyesClosed(2.5),
    FakeSegment.normal(6.0),
    FakeSegment.phone(4.0),
    FakeSegment.normal(6.0),
    FakeSegment.eyesClosed(3.0),
    FakeSegment.normal(4.0),
  ]);

  /// Every scenario above, for a picker on a debug screen.
  static const all = [calibration, eyesClosed, headDown, threeYawns, phone, faceOut, shortTrip];
}

/// Plays a [FakeScenario] as a [FrameSource].
///
/// * [realtime] true (screens): one frame every 1/[fps] s, on a timer.
///   [loop] plays it again and again (the clock keeps going forward).
/// * [realtime] false (tests): all frames as fast as possible; await [done].
class FakeFrameSource implements FrameSource {
  FakeFrameSource(
    this.scenario, {
    this.fps = 30,
    this.realtime = true,
    this.loop = false,
    this.width = 480,
    this.height = 720,
    this.phoneEveryN = 2,
  });

  final FakeScenario scenario;
  final int fps;
  final bool realtime;
  final bool loop;
  final int width, height;
  final int phoneEveryN;

  final StreamController<FrameResult> _frames = StreamController.broadcast();
  Timer? _timer;
  Iterator<FrameResult>? _it;
  double _t0 = 0.0;
  bool _running = false;
  Completer<void> _done = Completer<void>()..complete();

  /// No camera: the screens show a placeholder.
  @override
  CameraController? get controller => null;

  @override
  Stream<FrameResult> get frames => _frames.stream;

  /// Completes when the scenario has finished (never with [loop]) or [stop]
  /// was called.
  Future<void> get done => _done.future;

  bool get isRunning => _running;

  @override
  Future<void> start() async {
    if (_running) return;
    _running = true;
    _done = Completer<void>();
    _it = _nextRound();
    if (realtime) {
      _timer = Timer.periodic(Duration(microseconds: 1000000 ~/ fps), (_) => _tick());
    } else {
      unawaited(_runFast());
    }
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    _running = false;
    if (!_done.isCompleted) _done.complete();
  }

  Iterator<FrameResult> _nextRound() {
    final it = scenario
        .frames(fps: fps, t0: _t0, width: width, height: height, phoneEveryN: phoneEveryN)
        .iterator;
    _t0 += scenario.seconds;
    return it;
  }

  /// Emits one frame. Returns false when the scenario is over.
  bool _emitNext() {
    if (!_it!.moveNext()) {
      if (!loop) return false;
      _it = _nextRound();
      if (!_it!.moveNext()) return false;
    }
    _frames.add(_it!.current);
    return true;
  }

  void _tick() {
    if (!_running) return;
    if (!_emitNext()) unawaited(stop());
  }

  Future<void> _runFast() async {
    var n = 0;
    while (_running && _emitNext()) {
      // Let listeners run now and then, so stop() from a listener works.
      if (++n % 30 == 0) await Future<void>.delayed(Duration.zero);
    }
    await Future<void>.delayed(Duration.zero); // deliver the last frames
    await stop();
  }
}

// -----------------------------------------------------------------------------
// The fake face
// -----------------------------------------------------------------------------

/// 468 face points (pixels) that read back as the given values:
/// bothEyesAspectRatio == [ear], mouthAspectRatioOf == [mar], and
/// headPoseOf == ([pitch], [yaw], [roll]) degrees.
///
/// The 6 head-pose points are the 3D face model of head_pose.dart, turned by
/// the angles and projected with the same camera (focal = frame width). The
/// eyelids and lips are then placed around the projected corners, and the
/// other points make a face outline, so faceBox / checkPosition see a face
/// of normal size in the middle of the calibration oval.
List<Offset> fakeLandmarks({
  double ear = FakeSegment.openEar,
  double mar = FakeSegment.closedMouth,
  double pitch = 0.0,
  double yaw = 0.0,
  double roll = 0.0,
  double distance = 1.0,
  int width = 480,
  int height = 720,
}) {
  final f = width.toDouble(), cx = width / 2, cy = height / 2;
  final rot = _rotation(pitch, yaw, roll);
  // 430 mm away: the face is ~35% of the frame width. Moved up so the face
  // centre sits at guideCenterY (0.45 of the height).
  final tz = 430.0 * distance;
  final ty = (0.45 * height - cy) * tz / f;

  Offset project(List<double> p) {
    final x = rot[0] * p[0] + rot[1] * p[1] + rot[2] * p[2];
    final y = rot[3] * p[0] + rot[4] * p[1] + rot[5] * p[2] + ty;
    final z = rot[6] * p[0] + rot[7] * p[1] + rot[8] * p[2] + tz;
    return Offset(f * x / z + cx, f * y / z + cy);
  }

  // Face outline: an oval 150 x 170 mm, a bit behind the nose.
  final pts = List<Offset>.generate(FrameResult.landmarkCount, (i) {
    final a = 2 * math.pi * i / FrameResult.landmarkCount;
    return project([75.0 * math.cos(a), -10.0 + 85.0 * math.sin(a), 40.0]);
  });

  for (var k = 0; k < poseIds.length; k++) {
    pts[poseIds[k]] = project(modelPoints3d[k]);
  }

  // Eyes: outer corners are pose points 263 / 33; inner corners 15 mm from
  // the middle. Lids at 1/3 and 2/3 of the corner line, [ear] * width apart.
  void eye(List<int> ids, int innerId, List<double> inner) {
    pts[innerId] = project(inner);
    _lids(pts, ids[0], ids[3], [(ids[1], ids[5], 1 / 3), (ids[2], ids[4], 2 / 3)], ear);
  }

  eye(leftEyeIds, 362, const [-15.0, -32.7, 26.0]); // 362 .. 263 (-43.3)
  eye(rightEyeIds, 133, const [15.0, -32.7, 26.0]); // 33 (43.3) .. 133

  // Mouth: corners 61 / 291 next to pose points 57 / 287, then 3 lip pairs.
  pts[mouthIds[0]] = project(const [26.0, 28.9, 24.1]);
  pts[mouthIds[1]] = project(const [-26.0, 28.9, 24.1]);
  _lids(
      pts,
      mouthIds[0],
      mouthIds[1],
      [(mouthIds[2], mouthIds[3], 1 / 4), (mouthIds[4], mouthIds[5], 1 / 2), (mouthIds[6], mouthIds[7], 3 / 4)],
      mar);
  return pts;
}

/// Puts each (top, bottom) pair on the line between corners [a] and [b], at
/// [at] of the way, [ratio] * |a-b| apart, at a right angle to the line.
void _lids(List<Offset> pts, int a, int b, List<(int, int, double)> pairs, double ratio) {
  final pa = pts[a], pb = pts[b];
  final along = pb - pa;
  final len = along.distance;
  final normal = Offset(-along.dy, along.dx) / len; // unit, 90 deg to the line
  final half = normal * (ratio * len / 2);
  for (final (top, bottom, at) in pairs) {
    final mid = pa + along * at;
    pts[top] = mid - half;
    pts[bottom] = mid + half;
  }
}

/// Row-major rotation whose Euler angles (rotationToEuler) are
/// [pitch], [yaw], [roll] degrees. RQDecomp3x3 splits a rotation as
/// Rz(roll) * Ry(yaw) * Rx(pitch), so it is built in that order.
List<double> _rotation(double pitch, double yaw, double roll) {
  const toRad = math.pi / 180;
  final a = pitch * toRad, b = yaw * toRad, c = roll * toRad;
  final ca = math.cos(a), sa = math.sin(a);
  final cb = math.cos(b), sb = math.sin(b);
  final cc = math.cos(c), sc = math.sin(c);
  final rx = [
    [1.0, 0.0, 0.0],
    [0.0, ca, -sa],
    [0.0, sa, ca],
  ];
  final ry = [
    [cb, 0.0, sb],
    [0.0, 1.0, 0.0],
    [-sb, 0.0, cb],
  ];
  final rz = [
    [cc, -sc, 0.0],
    [sc, cc, 0.0],
    [0.0, 0.0, 1.0],
  ];
  List<List<double>> mul(List<List<double>> p, List<List<double>> q) => [
        for (var i = 0; i < 3; i++)
          [for (var j = 0; j < 3; j++) p[i][0] * q[0][j] + p[i][1] * q[1][j] + p[i][2] * q[2][j]]
      ];
  return [for (final row in mul(mul(rz, ry), rx)) ...row];
}
