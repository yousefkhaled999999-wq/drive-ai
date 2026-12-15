// All the numbers of the rules, in SECONDS and degrees.
//
// Same names as the settings at the top of step6_full_drowsiness.py and
// step7_drive_guard.py, in camelCase. The defaults are the Python values, so
// the golden test (test/golden_test.dart) can compare Dart with Python.
//
// When a number is changed after tuning on the phone (ON_DEVICE_ENGINE.md
// part 10), write the reason next to it.
import 'package:flutter/foundation.dart';

@immutable
class GuardConfig {
  const GuardConfig({
    // ---- Calibration position guide ----
    this.guideCenterX = 0.5,
    this.guideCenterY = 0.45,
    this.guideCenterTol = 0.10,
    this.faceMinWidth = 0.25,
    this.faceMaxWidth = 0.50,
    this.targetPitch = 0.0,
    this.pitchTol = 10.0,
    this.rollTol = 8.0,
    this.yawTol = 12.0,
    // ---- Calibration ----
    this.calibrationSec = 5.0,
    this.calibrationMaxFrameGap = 0.2,
    this.earRatio = 0.75,
    this.defaultEarThreshold = 0.21,
    this.minEarThreshold = 0.12,
    this.maxEarThreshold = 0.30,
    this.minCalibrationSamples = 30,
    // ---- Eyes ----
    this.eyeWarningSec = 1.0,
    this.eyeClosedSec = 2.0,
    this.eyeCriticalSec = 3.5,
    this.blinkGapSec = 0.3,
    // ---- PERCLOS ----
    this.perclosWindowSec = 60.0,
    this.perclosWarning = 0.15,
    this.perclosDrowsy = 0.30,
    this.perclosDrowsyOff = 0.25,
    this.perclosMinFill = 0.5,
    // ---- Mouth / yawn ----
    this.marThreshold = 0.5,
    this.yawnMinSec = 1.0,
    this.yawnShowSec = 3.0,
    this.mouthGapSec = 0.3,
    this.yawnWindowSec = 300.0,
    this.yawnsForWarning = 3,
    // ---- Head ----
    this.pitchThreshold = 20.0,
    this.headBackThreshold = 20.0,
    this.rollThreshold = 25.0,
    this.headWarningSec = 1.5,
    this.headDrowsySec = 2.5,
    this.headCriticalSec = 4.0,
    this.headGapSec = 0.3,
    this.headDownSign = 1,
    this.beepCooldownSec = 1.5,
    // ---- Face lost ----
    this.faceLostGraceSec = 0.5,
    this.faceLostWarningSec = 2.0,
    this.faceLostDrowsySec = 5.0,
    // ---- Phone (Step 7) ----
    this.phoneThreshold = 0.30,
    this.phoneSmoothSec = 0.5,
    this.phoneWarningSec = 1.0,
    this.phoneSec = 3.0,
    this.phoneGapSec = 0.5,
  });

  // ---- Calibration position guide ----
  // The driver must sit inside this frame, at this angle. Calibration only
  // counts the seconds where he is in position.

  /// Where the face center should be (fraction of frame width / height).
  final double guideCenterX, guideCenterY;

  /// Allowed distance from that point (fraction of the frame).
  final double guideCenterTol;

  /// Face width / frame width. Smaller = too far, bigger = too close.
  final double faceMinWidth, faceMaxWidth;

  /// Degrees. 0 = looking straight at the camera.
  final double targetPitch;
  final double pitchTol, rollTol, yawTol;

  // ---- Calibration ----
  /// Seconds IN POSITION, eyes open, looking ahead.
  final double calibrationSec;

  /// A time jump bigger than this (lag) counts as this much only.
  final double calibrationMaxFrameGap;

  /// Eye "closed" = EAR below this share of the driver's normal EAR.
  final double earRatio;

  /// Used if calibration fails (not enough face samples).
  final double defaultEarThreshold;

  /// Safety limits for the calibrated threshold.
  final double minEarThreshold, maxEarThreshold;
  final int minCalibrationSamples;

  // ---- Eyes ----
  /// Eyes closed this long -> WARNING (no sound).
  final double eyeWarningSec;

  /// Eyes closed this long -> DROWSY + beep. company_settings.eye_closed_sec.
  final double eyeClosedSec;

  /// Eyes closed this long -> CRITICAL.
  final double eyeCriticalSec;

  /// Eyes must stay OPEN this long before the closure timer resets.
  final double blinkGapSec;

  // ---- PERCLOS ----
  final double perclosWindowSec;
  final double perclosWarning;
  final double perclosDrowsy;

  /// Stays DROWSY until PERCLOS drops below this (no repeated alarms at 30%).
  final double perclosDrowsyOff;

  /// Share of the window that must be filled before PERCLOS is trusted.
  final double perclosMinFill;

  // ---- Mouth / yawn ----
  final double marThreshold;
  final double yawnMinSec;
  final double yawnShowSec;
  final double mouthGapSec;
  final double yawnWindowSec;
  final int yawnsForWarning;

  // ---- Head (compared with the driver's calibrated normal pose) ----
  /// Degrees DOWN (nodding forward).
  final double pitchThreshold;

  /// Degrees UP (head falling back on the seat).
  final double headBackThreshold;

  /// Degrees to either SIDE (head falling on the shoulder).
  final double rollThreshold;
  final double headWarningSec, headDrowsySec, headCriticalSec, headGapSec;

  /// +1 means "bigger pitch = head lower". Check once on the phone: look
  /// down, the pitch should go UP.
  final int headDownSign;

  /// The alarm sound repeats this often while the alarm is on.
  final double beepCooldownSec;

  // ---- Face lost ----
  /// The face model missing a few frames does NOT reset the timers.
  final double faceLostGraceSec;

  /// No face this long while driving normally -> WARNING.
  final double faceLostWarningSec;

  /// No face this long -> DROWSY + beep.
  final double faceLostDrowsySec;

  // ---- Phone (Step 7) ----
  /// Smoothed phone score at or above this = phone in hand.
  /// 0.30 = Step 7's DETECTOR_THRESHOLD for efficientdet_lite0 (the default
  /// model). For phone_model.tflite use model_config.json's threshold.
  final double phoneThreshold;

  /// Average the model output over the last this-many seconds.
  final double phoneSmoothSec;
  final double phoneWarningSec;

  /// Phone this long -> PHONE alarm + beep. company_settings.phone_sec.
  final double phoneSec;

  /// Phone must be gone this long before the timer resets.
  final double phoneGapSec;

  /// The two numbers the company can change (company_settings).
  GuardConfig withCompanySettings({double? eyeClosedSec, double? phoneSec}) =>
      GuardConfig(
        guideCenterX: guideCenterX,
        guideCenterY: guideCenterY,
        guideCenterTol: guideCenterTol,
        faceMinWidth: faceMinWidth,
        faceMaxWidth: faceMaxWidth,
        targetPitch: targetPitch,
        pitchTol: pitchTol,
        rollTol: rollTol,
        yawTol: yawTol,
        calibrationSec: calibrationSec,
        calibrationMaxFrameGap: calibrationMaxFrameGap,
        earRatio: earRatio,
        defaultEarThreshold: defaultEarThreshold,
        minEarThreshold: minEarThreshold,
        maxEarThreshold: maxEarThreshold,
        minCalibrationSamples: minCalibrationSamples,
        eyeWarningSec: eyeWarningSec,
        eyeClosedSec: eyeClosedSec ?? this.eyeClosedSec,
        eyeCriticalSec: eyeCriticalSec,
        blinkGapSec: blinkGapSec,
        perclosWindowSec: perclosWindowSec,
        perclosWarning: perclosWarning,
        perclosDrowsy: perclosDrowsy,
        perclosDrowsyOff: perclosDrowsyOff,
        perclosMinFill: perclosMinFill,
        marThreshold: marThreshold,
        yawnMinSec: yawnMinSec,
        yawnShowSec: yawnShowSec,
        mouthGapSec: mouthGapSec,
        yawnWindowSec: yawnWindowSec,
        yawnsForWarning: yawnsForWarning,
        pitchThreshold: pitchThreshold,
        headBackThreshold: headBackThreshold,
        rollThreshold: rollThreshold,
        headWarningSec: headWarningSec,
        headDrowsySec: headDrowsySec,
        headCriticalSec: headCriticalSec,
        headGapSec: headGapSec,
        headDownSign: headDownSign,
        beepCooldownSec: beepCooldownSec,
        faceLostGraceSec: faceLostGraceSec,
        faceLostWarningSec: faceLostWarningSec,
        faceLostDrowsySec: faceLostDrowsySec,
        phoneThreshold: phoneThreshold,
        phoneSmoothSec: phoneSmoothSec,
        phoneWarningSec: phoneWarningSec,
        phoneSec: phoneSec ?? this.phoneSec,
        phoneGapSec: phoneGapSec,
      );
}
