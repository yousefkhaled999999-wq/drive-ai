// Agreed in Phase 0 (docs/TEAM_SPLIT.md). Do not change without both people.
//
// What "the eyes" (CameraFrameSource / FakeFrameSource) hand to
// "the brain" (GuardBrain) for every processed camera frame.
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart';

@immutable
class FrameResult {
  const FrameResult({
    required this.t,
    required this.width,
    required this.height,
    this.landmarks,
    this.phoneScore,
    this.phoneBox,
  }) : assert(landmarks == null || landmarks.length >= landmarkCount,
            'landmarks must hold the 468 MediaPipe Face Mesh points');

  /// MediaPipe Face Mesh points, in the same order (and with the same
  /// indices) as the Python code: LEFT_EYE, RIGHT_EYE, MOUTH, POSE_IDS.
  static const int landmarkCount = 468;

  /// Time of the frame in seconds, from a clock that only goes forward
  /// (like Python's time.monotonic()). All the rules use seconds, never frames.
  final double t;

  /// Frame size in pixels AFTER it was rotated to portrait and mirrored.
  final int width;
  final int height;

  /// The 468 face points in pixels (same frame as [width] x [height]),
  /// or null when no face was found in this frame.
  final List<Offset>? landmarks;

  /// How sure the phone model is that a phone is in use, 0..1.
  /// null = the phone model did not run on this frame (it runs every 2nd-3rd frame).
  final double? phoneScore;

  /// Where the phone is (object detector only), or null.
  final Rect? phoneBox;

  bool get hasFace => landmarks != null;
}
