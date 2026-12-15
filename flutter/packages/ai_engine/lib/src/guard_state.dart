// Agreed in Phase 0 (docs/TEAM_SPLIT.md). Do not change without both people.
//
// What GuardBrain gives the app: one GuardState per frame (for the screens)
// and one GuardEvent when an episode ends (for the trip summary / server).
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';

/// What the screens show. When several rules are true, the highest wins:
/// critical > drowsy > phone > warning > safe.
enum GuardLevel {
  /// First-time (or repeated) calibration is running.
  calibrating,

  /// Driving normally. Python: ALERT.
  safe,

  /// Something is starting (eyes closed 1 s, head tilted 1.5 s, a yawn,
  /// PERCLOS 15%, phone 1 s, no face 2 s). No sound.
  warning,

  /// Drowsiness alarm with sound (eyes closed 2 s, head 2.5 s, PERCLOS 30%,
  /// no face 5 s).
  drowsy,

  /// Same as drowsy, but longer (eyes closed 3.5 s, head 4 s).
  critical,

  /// Phone in hand for 3 s, alarm with sound.
  phone,
}

/// Why the level is what it is. The screens turn it into text with tr().
enum GuardReason {
  none,
  eyesClosed,
  headDown,
  headBack,
  headSide,
  yawn, // one yawn, shown for 3 s
  manyYawns, // 3 yawns in 5 min
  perclos,
  faceLost, // no face while driving normally
  phone,
}

enum CalibrationStatus {
  /// A saved driver profile was loaded, no calibration this run.
  notNeeded,

  /// Counting: see GuardState.calibrationProgress and positionHints.
  inProgress,

  /// Done and the driver profile was saved on the phone.
  succeeded,

  /// Not enough good samples. Nothing was saved; the driver must try again.
  failed,
}

@immutable
class GuardState {
  const GuardState({
    required this.t,
    required this.level,
    this.reason = GuardReason.none,
    this.shouldBeep = false,
    this.faceFound = false,
    this.faceOutOfView = false,
    this.ear,
    this.mar,
    this.pitch,
    this.roll,
    this.perclos,
    this.eyeClosedSec = 0,
    this.headTiltSec = 0,
    this.yawnsLast5Min = 0,
    this.phoneScore = 0,
    this.phoneSec = 0,
    this.calibrationStatus = CalibrationStatus.notNeeded,
    this.calibrationProgress = 0,
    this.inPosition = false,
    this.positionHints = const [],
    this.frameWidth = 0,
    this.frameHeight = 0,
    this.faceBox,
    this.phoneBox,
    this.lastAlarmLatencyMs,
  });

  /// Seconds, same clock as FrameResult.t.
  final double t;

  final GuardLevel level;
  final GuardReason reason;

  /// true while level is drowsy, critical or phone. The app (ai_bridge.dart)
  /// plays AlarmSound and repeats it every 1.5 s while this stays true.
  final bool shouldBeep;

  // ---- face ----
  final bool faceFound;

  /// The face left the camera while the head was tilting or the eyes were
  /// closed, so the episode keeps counting (Python: "(face out of view)").
  final bool faceOutOfView;

  // ---- measurements (null when there is no face) ----
  final double? ear;
  final double? mar;
  final double? pitch;
  final double? roll;

  /// Eyes-closed share of the last 60 s, 0..1. null for the first 30 s.
  final double? perclos;

  final double eyeClosedSec;
  final double headTiltSec;
  final int yawnsLast5Min;

  // ---- phone ----
  /// Smoothed phone score (average of the last 0.5 s), 0..1.
  final double phoneScore;
  final double phoneSec;

  // ---- calibration ----
  final CalibrationStatus calibrationStatus;

  /// 0..1. Only counts while the driver is in position.
  final double calibrationProgress;

  /// Face inside the oval, at the right distance and angle.
  final bool inPosition;

  /// English hints, the same text as Python's check_position
  /// (e.g. 'Move closer', 'Raise your head'). Show them with tr(hint) and
  /// add each one to lib/l10n/ar.dart.
  final List<String> positionHints;

  // ---- drawing (pixels of the processed frame) ----
  final int frameWidth;
  final int frameHeight;
  final Rect? faceBox;
  final Rect? phoneBox;

  /// Debug: time between a rule becoming true and the alarm, for the last
  /// alarm (target < 2000 ms).
  final double? lastAlarmLatencyMs;

  bool get isAlarm =>
      level == GuardLevel.drowsy ||
      level == GuardLevel.critical ||
      level == GuardLevel.phone;
}

/// The 4 event types the app and the server know (TripEvent in
/// lib/services/api_service.dart, risk_events table). PERCLOS is not an event.
enum GuardEventType {
  eyeClosure('EYE_CLOSURE'),
  headNod('HEAD_NOD'),
  yawn('YAWN'),
  phoneUse('PHONE_USE');

  const GuardEventType(this.apiName);

  /// The name used by TripTimerController.recordEvent and the server.
  final String apiName;
}

/// One finished episode, logged with the same rules as Python:
/// EYE_CLOSURE >= 2 s, HEAD_NOD >= 2.5 s, YAWN >= 1 s, PHONE_USE >= 3 s.
@immutable
class GuardEvent {
  const GuardEvent({
    required this.type,
    required this.startTime,
    required this.startSec,
    required this.durationSec,
    this.direction,
  });

  final GuardEventType type;

  /// Wall-clock start of the episode (Python: start_time).
  final DateTime startTime;

  /// Same start on the engine clock (FrameResult.t), for tests.
  final double startSec;

  final double durationSec;

  /// HEAD_NOD only: 'down', 'back' or 'to the side' (same text as Python).
  final String? direction;

  Map<String, Object?> toJson() => {
        'type': type.apiName,
        'start_time': startTime.toIso8601String(),
        'duration_sec': double.parse(durationSec.toStringAsFixed(2)),
        if (direction != null) 'direction': direction,
      };
}
