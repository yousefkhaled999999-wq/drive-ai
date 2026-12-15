// GuardBrain: FrameSource -> Stream<GuardState> + Stream<GuardEvent>.
//
// The per-frame loop of step7_drive_guard.py's run_loop (which is Step 6's
// loop + the phone), without the drawing and the beep: the app does those
// (lib/services/ai_bridge.dart) from GuardState.shouldBeep.
// The screens talk to this class only; they do not know if the source
// behind it is the real camera or FakeFrameSource.
import 'dart:async';
import 'dart:ui' show Rect;

import 'package:camera/camera.dart';

import 'driver_profile.dart';
import 'drowsiness.dart';
import 'frame_result.dart';
import 'frame_source.dart';
import 'guard_config.dart';
import 'guard_state.dart';
import 'head_pose.dart';
import 'measurements.dart';
import 'phone_logic.dart';

enum GuardMode {
  /// Always calibrate first (first drive, or Settings -> Recalibrate face).
  calibration,

  /// Use the saved driver profile; calibrate only if there is none.
  monitoring,
}

class GuardBrain {
  /// [driverId]: the profile is loaded / saved under this id
  /// (DriverProfileStore). null = nothing is loaded or saved.
  GuardBrain(
    this.source, {
    this.config = const GuardConfig(),
    this.driverId,
    DriverProfileStore profileStore = const DriverProfileStore(),
    DateTime Function()? now,
  })  : _store = profileStore,
        detector = DrowsinessDetector(config: config, now: now),
        phone = PhoneLogic(config: config, now: now);

  final FrameSource source;
  final GuardConfig config;
  final String? driverId;
  final DriverProfileStore _store;

  /// The Step 6 / Step 7 logic (public for the debug screen and tests).
  final DrowsinessDetector detector;
  final PhoneLogic phone;

  final StreamController<GuardState> _states = StreamController.broadcast();
  final StreamController<GuardEvent> _events = StreamController.broadcast();
  StreamSubscription<FrameResult>? _sub;

  GuardState _state = const GuardState(t: 0, level: GuardLevel.calibrating);
  CalibrationStatus _calibration = CalibrationStatus.inProgress;
  DriverProfile? _profile;
  Future<void> _saving = Future.value();
  int _drowsyEventsSent = 0, _phoneEventsSent = 0;
  int _drowsyLatencies = 0, _phoneLatencies = 0;
  double? _lastLatencyMs;

  /// For CameraPreview. null with FakeFrameSource (show a placeholder).
  CameraController? get controller => source.controller;

  /// One state per frame.
  Stream<GuardState> get states => _states.stream;

  /// One event when an episode ends (EYE_CLOSURE, HEAD_NOD, YAWN, PHONE_USE).
  Stream<GuardEvent> get events => _events.stream;

  /// The last state sent on [states].
  GuardState get state => _state;

  /// The profile in use: loaded at start, or made by the last calibration.
  DriverProfile? get profile => _profile;

  /// Completes when the last calibrated profile is saved on the phone.
  Future<void> get profileSaved => _saving;

  bool get isRunning => _sub != null;

  /// Starts listening to [source], then starts it.
  ///
  /// [profile]: use this profile (no calibration). When null and [mode] is
  /// monitoring, the saved profile of [driverId] is loaded; if there is none,
  /// the driver calibrates first.
  Future<void> start({DriverProfile? profile, GuardMode mode = GuardMode.monitoring}) async {
    if (isRunning) return;
    if (mode == GuardMode.calibration) {
      recalibrate();
    } else {
      final p = profile ?? (driverId == null ? null : await _store.load(driverId!));
      if (p != null) {
        detector.loadProfile(p);
        _profile = p;
        _calibration = CalibrationStatus.notNeeded;
      } else {
        recalibrate();
      }
    }
    _sub = source.frames.listen(handleFrame);
    await source.start();
  }

  Future<void> stop() async {
    // No more frames from here on. The cancel future is not awaited: under
    // the widget-test fake clock it never completes.
    unawaited(_sub?.cancel());
    _sub = null;
    await source.stop();
  }

  /// Stops and closes the streams. The brain cannot be started again.
  Future<void> dispose() async {
    await stop();
    // Not awaited: close() waits until every listener got the done event,
    // and a listener that never reads would block dispose forever.
    unawaited(_states.close());
    unawaited(_events.close());
  }

  /// Calibrate again (Python: the 'c' key). The events so far are kept.
  void recalibrate() {
    detector.recalibrate();
    _calibration = CalibrationStatus.inProgress;
  }

  /// Runs the rules on one frame, sends the new state (and any finished
  /// events) and returns it. Called for every frame of [source]; tests can
  /// also call it directly.
  GuardState handleFrame(FrameResult f) {
    final t = f.t;
    final wasCalibrated = detector.calibrated;

    // ---- Phone: only after calibration, on frames where the model ran ----
    if (wasCalibrated && f.phoneScore != null) {
      phone.update(f.phoneScore!, t);
      phone.box = f.phoneBox;
    }

    // ---- Drowsiness: exactly the Step 6 loop ----
    double? ear, mar, pitch, roll;
    var hints = const [noFaceHint];
    var inPosition = false;
    Rect? box;
    final lm = f.landmarks;
    if (lm != null) {
      ear = bothEyesAspectRatio(lm);
      mar = mouthAspectRatioOf(lm);
      final pose = headPoseOf(lm, f.width, f.height);
      pitch = pose?.pitch;
      roll = pose?.roll;
      if (!detector.calibrated) {
        hints = checkPosition(faceBox(lm, f.width, f.height, pad: 0), f.width, f.height,
            pitch, pose?.yaw, roll,
            config: config);
        inPosition = hints.isEmpty;
      }
      detector.update(ear, mar, pitch, t, roll: roll, inPosition: inPosition);
      box = faceBox(lm, f.width, f.height);
    } else {
      detector.faceLost(t);
    }

    // ---- Calibration just finished on this frame: save the profile once ----
    if (detector.calibrated && !wasCalibrated) {
      final p = detector.profile();
      if (p == null) {
        _calibration = CalibrationStatus.failed; // nothing saved
      } else {
        _calibration = CalibrationStatus.succeeded;
        _profile = p;
        if (driverId != null) {
          _saving = _store.save(driverId!, p).then((saved) => _profile = saved);
        }
      }
    }

    _sendNewEvents();
    _state = _buildState(f, t,
        ear: ear,
        mar: mar,
        pitch: pitch,
        roll: roll,
        hints: detector.calibrated ? const [] : hints,
        inPosition: inPosition,
        box: box);
    if (!_states.isClosed) _states.add(_state);
    return _state;
  }

  void _sendNewEvents() {
    for (; _drowsyEventsSent < detector.events.length; _drowsyEventsSent++) {
      if (!_events.isClosed) _events.add(detector.events[_drowsyEventsSent]);
    }
    for (; _phoneEventsSent < phone.events.length; _phoneEventsSent++) {
      if (!_events.isClosed) _events.add(phone.events[_phoneEventsSent]);
    }
    if (detector.alarmLatencies.length > _drowsyLatencies) {
      _drowsyLatencies = detector.alarmLatencies.length;
      _lastLatencyMs = detector.alarmLatencies.last * 1000;
    }
    if (phone.alarmLatencies.length > _phoneLatencies) {
      _phoneLatencies = phone.alarmLatencies.length;
      _lastLatencyMs = phone.alarmLatencies.last * 1000;
    }
  }

  GuardState _buildState(
    FrameResult f,
    double t, {
    required double? ear,
    required double? mar,
    required double? pitch,
    required double? roll,
    required List<String> hints,
    required bool inPosition,
    required Rect? box,
  }) {
    final calibrated = detector.calibrated;
    var level = detector.state.guardLevel;
    var reason = calibrated ? detector.reasonCode : GuardReason.none;

    // One screen for both: critical > drowsy > phone > warning > safe.
    if (calibrated) {
      if (phone.state == PhoneState.alarm && _rank(level) < _rank(GuardLevel.phone)) {
        level = GuardLevel.phone;
        reason = GuardReason.phone;
      } else if (phone.state == PhoneState.warning && level == GuardLevel.safe) {
        level = GuardLevel.warning;
        reason = GuardReason.phone;
      }
    }

    return GuardState(
      t: t,
      level: level,
      reason: reason,
      // Python: one alarm for both, drowsy OR phone.
      shouldBeep: calibrated && (detector.shouldBeep || phone.shouldBeep),
      faceFound: f.hasFace,
      faceOutOfView: detector.faceOutOfView,
      ear: ear,
      mar: mar,
      pitch: pitch,
      roll: roll,
      perclos: calibrated ? detector.perclosOrNull : null,
      eyeClosedSec: detector.eyeTimer.duration(t),
      headTiltSec: detector.headTimer.duration(t),
      yawnsLast5Min: detector.yawnTimes.length,
      phoneScore: phone.avgProb,
      phoneSec: phone.seconds(t),
      calibrationStatus: _calibration,
      calibrationProgress: calibrated ? 1.0 : detector.calibrator.progress(),
      inPosition: inPosition,
      positionHints: hints,
      frameWidth: f.width,
      frameHeight: f.height,
      faceBox: box,
      phoneBox: phone.state == PhoneState.ok ? null : phone.box,
      lastAlarmLatencyMs: _lastLatencyMs,
    );
  }

  static int _rank(GuardLevel l) => switch (l) {
        GuardLevel.calibrating || GuardLevel.safe => 0,
        GuardLevel.warning => 1,
        GuardLevel.phone => 2,
        GuardLevel.drowsy => 3,
        GuardLevel.critical => 4,
      };
}
