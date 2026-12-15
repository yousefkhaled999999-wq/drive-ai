// Pure math on the face points (Step 6 "MEASUREMENTS").
//
// The points are already in pixels (FrameResult.landmarks), so there is no
// to_pixels() step like in Python.
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'guard_config.dart';

/// MediaPipe Face Mesh indices, same numbers as Python.
const List<int> leftEyeIds = [362, 385, 387, 263, 373, 380];
const List<int> rightEyeIds = [33, 160, 158, 133, 153, 144];

/// [left corner, right corner, then 3 (top, bottom) pairs of the inner lips].
const List<int> mouthIds = [61, 291, 81, 178, 13, 14, 311, 402];

/// Nose, chin, eye corners, mouth corners (same order as modelPoints3d).
const List<int> poseIds = [1, 152, 263, 33, 287, 57];

/// Shown during calibration when there is no face at all (Python run_loop).
const String noFaceHint = 'Put your face inside the oval';

/// The points at [ids], in that order.
List<Offset> pickPoints(List<Offset> landmarks, List<int> ids) =>
    [for (final i in ids) landmarks[i]];

/// pts = 6 eye points (corner, top1, top2, corner, bottom2, bottom1).
double eyeAspectRatio(List<Offset> pts) {
  final vertical1 = (pts[1] - pts[5]).distance;
  final vertical2 = (pts[2] - pts[4]).distance;
  final horizontal = (pts[0] - pts[3]).distance;
  if (horizontal == 0) return 0.0;
  return (vertical1 + vertical2) / (2.0 * horizontal);
}

/// pts = 8 mouth points in the [mouthIds] order.
/// ~0.0 closed, ~0.3 talking, >0.6 yawning.
double mouthAspectRatio(List<Offset> pts) {
  final horizontal = (pts[0] - pts[1]).distance;
  if (horizontal == 0) return 0.0;
  final vertical = ((pts[2] - pts[3]).distance +
          (pts[4] - pts[5]).distance +
          (pts[6] - pts[7]).distance) /
      3.0;
  return vertical / horizontal;
}

/// Average EAR of both eyes, from all 468 points (Python run_loop).
double bothEyesAspectRatio(List<Offset> landmarks) =>
    (eyeAspectRatio(pickPoints(landmarks, leftEyeIds)) +
        eyeAspectRatio(pickPoints(landmarks, rightEyeIds))) /
    2.0;

/// MAR from all 468 points.
double mouthAspectRatioOf(List<Offset> landmarks) =>
    mouthAspectRatio(pickPoints(landmarks, mouthIds));

/// Keep an angle in [-90, 90]. Safety net: 178 -> -2, -175 -> 5.
double normalizeAngle(double angle) {
  if (angle > 90) return angle - 180;
  if (angle < -90) return angle + 180;
  return angle;
}

/// Box around all face points (pixels) with [pad] padding on each side,
/// kept inside the frame. Whole pixels, like Python's int().
Rect faceBox(List<Offset> points, int frameW, int frameH, {double pad = 0.1}) {
  var x1 = double.infinity, y1 = double.infinity;
  var x2 = double.negativeInfinity, y2 = double.negativeInfinity;
  for (final p in points) {
    x1 = math.min(x1, p.dx);
    y1 = math.min(y1, p.dy);
    x2 = math.max(x2, p.dx);
    y2 = math.max(y2, p.dy);
  }
  final padX = (x2 - x1) * pad, padY = (y2 - y1) * pad;
  return Rect.fromLTRB(
    math.max(0.0, x1 - padX).truncateToDouble(),
    math.max(0.0, y1 - padY).truncateToDouble(),
    math.min(frameW - 1.0, x2 + padX).truncateToDouble(),
    math.min(frameH - 1.0, y2 + padY).truncateToDouble(),
  );
}

/// Is the driver inside the calibration guide, at the right angle?
///
/// [box] = face box in pixels (faceBox(..., pad: 0)). Returns the hints to
/// show, in English (the screen shows them with tr()). An EMPTY list means
/// "in position". The preview is mirrored, so "Move right" moves the face to
/// the right on screen.
List<String> checkPosition(
  Rect box,
  int frameW,
  int frameH,
  double? pitch,
  double? yaw,
  double? roll, {
  GuardConfig config = const GuardConfig(),
}) {
  final c = config;
  final hints = <String>[];
  final faceW = (box.right - box.left) / frameW;
  final cx = (box.left + box.right) / 2 / frameW;
  final cy = (box.top + box.bottom) / 2 / frameH;

  if (faceW < c.faceMinWidth) {
    hints.add('Move closer to the camera');
  } else if (faceW > c.faceMaxWidth) {
    hints.add('Move back from the camera');
  }

  if (cx < c.guideCenterX - c.guideCenterTol) {
    hints.add('Move right');
  } else if (cx > c.guideCenterX + c.guideCenterTol) {
    hints.add('Move left');
  }
  if (cy < c.guideCenterY - c.guideCenterTol) {
    hints.add('Move down a little');
  } else if (cy > c.guideCenterY + c.guideCenterTol) {
    hints.add('Move up a little');
  }

  if (pitch == null) {
    hints.add('Look straight at the camera');
    return hints;
  }
  final down = (pitch - c.targetPitch) * c.headDownSign;
  if (down > c.pitchTol) {
    hints.add('Raise your head');
  } else if (down < -c.pitchTol) {
    hints.add('Lower your head');
  }
  if (roll != null && roll.abs() > c.rollTol) {
    hints.add('Keep your head straight');
  }
  if (yaw != null && yaw.abs() > c.yawTol) {
    hints.add('Look straight at the camera');
  }
  return hints;
}

/// Every hint text checkPosition() can return, plus [noFaceHint].
/// The app's l10n test can check each one has an Arabic translation.
const List<String> allPositionHints = [
  noFaceHint,
  'Move closer to the camera',
  'Move back from the camera',
  'Move right',
  'Move left',
  'Move down a little',
  'Move up a little',
  'Look straight at the camera',
  'Raise your head',
  'Lower your head',
  'Keep your head straight',
];
