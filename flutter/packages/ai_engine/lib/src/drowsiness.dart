// DrowsinessDetector: all the Step 6 rules, line by line from
// step6_full_drowsiness.py. Call update() once per frame with a face, and
// faceLost() once per frame without one. Times are seconds (FrameResult.t).
import 'dart:collection';
import 'dart:math' as math;

import 'calibrator.dart';
import 'driver_profile.dart';
import 'guard_config.dart';
import 'guard_state.dart';
import 'py_round.dart';
import 'sustained_timer.dart';

/// Python: ALERT, WARNING, DROWSY, CRITICAL, CALIBRATING.
enum DrowsinessState {
  alert('ALERT', 0),
  warning('WARNING', 1),
  drowsy('DROWSY', 2),
  critical('CRITICAL', 3),
  calibrating('CALIBRATING', 0);

  const DrowsinessState(this.pythonName, this.rank);

  /// The Python string, for logs and the golden test.
  final String pythonName;

  /// Python's LEVEL (CALIBRATING is not in LEVEL, so it counts as 0).
  final int rank;

  GuardLevel get guardLevel => switch (this) {
        alert => GuardLevel.safe,
        warning => GuardLevel.warning,
        drowsy => GuardLevel.drowsy,
        critical => GuardLevel.critical,
        calibrating => GuardLevel.calibrating,
      };
}

class _Candidate {
  const _Candidate(this.state, this.reason, this.code, this.ruleTime);
  final DrowsinessState state;
  final String reason;
  final GuardReason code;

  /// When the rule became true (for the alarm latency), or null.
  final double? ruleTime;
}

class DrowsinessDetector {
  DrowsinessDetector({this.config = const GuardConfig(), DateTime Function()? now})
      : _now = now ?? DateTime.now {
    recalibrate();
  }

  final GuardConfig config;
  final DateTime Function() _now;

  // Session history: kept when the driver recalibrates.
  /// Finished events, like the risk_events table.
  final List<GuardEvent> events = [];

  /// Seconds between "rule met" and the alarm.
  final List<double> alarmLatencies = [];

  late Calibrator calibrator;
  late bool calibrated;
  late double earThreshold;
  double? baselineEar;
  late double baselinePitch;
  late double baselineRoll;

  /// Last direction the head was tilted: 'down', 'back', 'to the side' or ''.
  late String headDirection;

  late SustainedTimer eyeTimer;
  late SustainedTimer headTimer;
  late SustainedTimer mouthTimer;
  final ListQueue<(double, bool)> _perclosSamples = ListQueue();
  int _perclosClosed = 0;

  /// PERCLOS DROWSY is on (hysteresis 30% on / 25% off).
  late bool perclosAlarm;

  /// Seconds per direction in the current head episode (insertion ordered,
  /// like a Python dict).
  Map<String, double> headDirTime = {};
  double? lastFrameT;
  final ListQueue<double> yawnTimes = ListQueue();
  late bool _yawnCounted;

  late DrowsinessState state;

  /// Python's reason text, e.g. 'eyes closed 2.1s', 'head down 2.6s (face out of view)'.
  late String reason;

  /// The same reason, for the screens.
  late GuardReason reasonCode;

  /// PERCLOS of the last update, 0 while there is not enough history.
  late double perclos;

  /// PERCLOS of the last update, or null while there is not enough history.
  double? perclosOrNull;

  /// Time the face disappeared (null = face visible).
  double? faceLostSince;

  /// Head tilting / eyes closed when the face disappeared.
  late bool lostWhileRisky;

  /// The face is gone and the episode keeps counting (head fell out of view).
  bool get faceOutOfView => faceLostSince != null && lostWhileRisky && calibrated;

  /// Calibration ended with too few samples: nothing to save.
  bool get calibrationFailed => calibrated && baselineEar == null;

  bool get shouldBeep =>
      state == DrowsinessState.drowsy || state == DrowsinessState.critical;

  void recalibrate() {
    calibrator = Calibrator(config);
    calibrated = false;
    earThreshold = config.defaultEarThreshold;
    baselineEar = null;
    baselinePitch = 0.0;
    baselineRoll = 0.0;
    headDirection = '';

    eyeTimer = SustainedTimer(config.blinkGapSec);
    headTimer = SustainedTimer(config.headGapSec);
    mouthTimer = SustainedTimer(config.mouthGapSec);
    _perclosSamples.clear();
    _perclosClosed = 0;
    perclosAlarm = false;
    headDirTime = {};
    lastFrameT = null;
    yawnTimes.clear();
    _yawnCounted = false;

    state = DrowsinessState.calibrating;
    reason = '';
    reasonCode = GuardReason.none;
    perclos = 0.0;
    perclosOrNull = null;
    faceLostSince = null;
    lostWhileRisky = false;
  }

  // ---- helpers ----
  double? _updatePerclos(bool eyeClosed, double t) {
    _perclosSamples.add((t, eyeClosed));
    if (eyeClosed) _perclosClosed++;
    while (_perclosSamples.isNotEmpty &&
        t - _perclosSamples.first.$1 > config.perclosWindowSec) {
      if (_perclosSamples.removeFirst().$2) _perclosClosed--;
    }
    final covered = t - _perclosSamples.first.$1;
    if (covered < config.perclosWindowSec * config.perclosMinFill) {
      return null; // not enough history yet
    }
    return _perclosClosed / _perclosSamples.length;
  }

  void _updateYawns(double mouthSec, double t) {
    if (mouthSec >= config.yawnMinSec && !_yawnCounted) {
      yawnTimes.add(t);
      _yawnCounted = true;
    }
    if (mouthSec == 0.0) _yawnCounted = false;
    while (yawnTimes.isNotEmpty && t - yawnTimes.first > config.yawnWindowSec) {
      yawnTimes.removeFirst();
    }
  }

  /// The direction the head spent the MOST time in during this episode (the
  /// head can go to the side and then a bit back while falling).
  String _mainHeadDirection() {
    if (headDirTime.isEmpty) return headDirection;
    String? best;
    var bestSec = double.negativeInfinity;
    headDirTime.forEach((dir, sec) {
      if (sec > bestSec) {
        best = dir;
        bestSec = sec;
      }
    });
    return best!;
  }

  void _logFinishedEvents(double t) {
    final checks = [
      (eyeTimer, GuardEventType.eyeClosure, config.eyeClosedSec),
      (headTimer, GuardEventType.headNod, config.headDrowsySec),
      (mouthTimer, GuardEventType.yawn, config.yawnMinSec),
    ];
    for (final (timer, type, minSec) in checks) {
      final d = timer.finishedDuration;
      if (d != null && d >= minSec) {
        final start = timer.finishedStart!;
        events.add(GuardEvent(
          type: type,
          startTime: _wallClock(start, t),
          startSec: pyRound(start, 2),
          durationSec: pyRound(d, 2),
          direction: type == GuardEventType.headNod ? _mainHeadDirection() : null,
        ));
      }
    }
    if (headTimer.finishedDuration != null) {
      headDirTime = {}; // head episode over: next one starts fresh
    }
  }

  /// Wall-clock time of engine time [at], seen from engine time [t] (now).
  DateTime _wallClock(double at, double t) =>
      _now().subtract(Duration(microseconds: ((t - at) * 1e6).round()));

  /// Returns 'down', 'back', 'to the side' or '' (head is normal).
  String _headDirection(double? pitch, double? roll) {
    if (pitch == null) return '';
    final down = (pitch - baselinePitch) * config.headDownSign;
    if (down > config.pitchThreshold) return 'down';
    if (-down > config.headBackThreshold) return 'back';
    if (roll != null && (roll - baselineRoll).abs() > config.rollThreshold) {
      return 'to the side';
    }
    return '';
  }

  // ---- driver profile ----
  /// The calibrated values to save, or null if calibration failed / not done.
  DriverProfile? profile() {
    if (!calibrated || baselineEar == null) return null;
    return DriverProfile(
      earThreshold: pyRound(earThreshold, 4),
      baselineEar: pyRound(baselineEar!, 4),
      baselinePitch: pyRound(baselinePitch, 2),
      baselineRoll: pyRound(baselineRoll, 2),
    );
  }

  /// Use a saved profile: no calibration needed, detection starts right away.
  void loadProfile(DriverProfile profile) {
    recalibrate();
    earThreshold = profile.earThreshold;
    baselineEar = profile.baselineEar;
    baselinePitch = profile.baselinePitch;
    baselineRoll = profile.baselineRoll;
    calibrated = true;
    state = DrowsinessState.alert;
  }

  // ---- main entry point: call once per frame with a face ----
  /// [pitch], [roll]: degrees, or null when the head pose failed.
  /// [inPosition]: only used during calibration (see checkPosition()).
  DrowsinessState update(double ear, double mar, double? pitch, double t,
      {double? roll = 0.0, bool inPosition = true}) {
    faceLostSince = null;
    if (!calibrated) {
      if (!inPosition) {
        calibrator.pause();
        state = DrowsinessState.calibrating;
        return state;
      }
      calibrator.add(ear, pitch, roll, t);
      if (calibrator.progress() < 1.0) {
        state = DrowsinessState.calibrating;
        return state;
      }
      final r = calibrator.result();
      earThreshold = r.earThreshold;
      baselineEar = r.baselineEar;
      baselinePitch = r.baselinePitch;
      baselineRoll = r.baselineRoll;
      calibrated = true;
    }

    final eyeClosed = ear < earThreshold;
    final direction = _headDirection(pitch, roll);
    final headDown = direction != ''; // down, back or to the side
    final frameDt = lastFrameT == null ? 0.0 : math.min(t - lastFrameT!, 0.2);
    lastFrameT = t;
    if (headDown) {
      headDirection = direction;
      headDirTime[direction] = (headDirTime[direction] ?? 0.0) + math.max(frameDt, 1e-3);
    }
    final mouthOpen = mar > config.marThreshold;

    final eyeSec = eyeTimer.update(eyeClosed, t);
    final headSec = headTimer.update(headDown, t);
    final mouthSec = mouthTimer.update(mouthOpen, t);
    final p = _updatePerclos(eyeClosed, t);
    perclosOrNull = p;
    perclos = p ?? 0.0;
    _updateYawns(mouthSec, t);
    _logFinishedEvents(t);

    return _setState(_ruleCandidates(eyeSec, headSec, p, t), t);
  }

  /// Each rule gives a level; the highest one wins.
  List<_Candidate> _ruleCandidates(double eyeSec, double headSec, double? perclos, double t) {
    final c = config;
    final candidates = [const _Candidate(DrowsinessState.alert, '', GuardReason.none, null)];
    final eyeText = 'eyes closed ${pyFixed(eyeSec, 1)}s';
    if (eyeSec >= c.eyeCriticalSec) {
      candidates.add(_Candidate(DrowsinessState.critical, eyeText, GuardReason.eyesClosed,
          eyeTimer.start! + c.eyeCriticalSec));
    } else if (eyeSec >= c.eyeClosedSec) {
      candidates.add(_Candidate(DrowsinessState.drowsy, eyeText, GuardReason.eyesClosed,
          eyeTimer.start! + c.eyeClosedSec));
    } else if (eyeSec >= c.eyeWarningSec) {
      candidates.add(_Candidate(DrowsinessState.warning, eyeText, GuardReason.eyesClosed, null));
    }

    final headDir = _mainHeadDirection();
    final headText = 'head $headDir ${pyFixed(headSec, 1)}s';
    final headCode = switch (headDir) {
      'back' => GuardReason.headBack,
      'to the side' => GuardReason.headSide,
      _ => GuardReason.headDown,
    };
    if (headSec >= c.headCriticalSec) {
      candidates.add(_Candidate(
          DrowsinessState.critical, headText, headCode, headTimer.start! + c.headCriticalSec));
    } else if (headSec >= c.headDrowsySec) {
      candidates.add(_Candidate(
          DrowsinessState.drowsy, headText, headCode, headTimer.start! + c.headDrowsySec));
    } else if (headSec >= c.headWarningSec) {
      candidates.add(_Candidate(DrowsinessState.warning, headText, headCode, null));
    }

    if (perclos != null) {
      if (perclos >= c.perclosDrowsy) {
        perclosAlarm = true;
      } else if (perclos < c.perclosDrowsyOff) {
        perclosAlarm = false;
      }
      final text = 'PERCLOS ${pyFixed(perclos * 100, 0)}%';
      if (perclosAlarm) {
        candidates.add(_Candidate(DrowsinessState.drowsy, text, GuardReason.perclos, t));
      } else if (perclos >= c.perclosWarning) {
        candidates.add(_Candidate(DrowsinessState.warning, text, GuardReason.perclos, null));
      }
    }

    if (yawnTimes.length >= c.yawnsForWarning) {
      candidates.add(_Candidate(DrowsinessState.warning,
          '${yawnTimes.length} yawns in 5 min', GuardReason.manyYawns, null));
    } else if (yawnTimes.isNotEmpty && t - yawnTimes.last <= c.yawnShowSec) {
      candidates.add(const _Candidate(DrowsinessState.warning, 'yawn', GuardReason.yawn, null));
    }
    return candidates;
  }

  DrowsinessState _setState(List<_Candidate> candidates, double t, {String note = ''}) {
    // The FIRST candidate with the highest level wins, like Python's max().
    var best = candidates.first;
    for (final c in candidates.skip(1)) {
      if (c.state.rank > best.state.rank) best = c;
    }
    var newReason = best.reason;
    if (newReason.isNotEmpty && note.isNotEmpty) newReason += note;

    // Alarm latency: time between the rule being met and the alarm (NFR3: < 2 s)
    if (best.state.rank >= DrowsinessState.drowsy.rank &&
        best.state.rank > state.rank &&
        best.ruleTime != null) {
      alarmLatencies.add(t - best.ruleTime!);
    }

    state = best.state;
    reason = newReason;
    reasonCode = best.code;
    return state;
  }

  /// No face this frame.
  ///
  /// * Face vanished WHILE the head was tilting or the eyes were closed
  ///   (1 s+): the head most likely fell out of the camera view, so the
  ///   episode CONTINUES and keeps escalating. The alarm does not disappear.
  /// * Face vanished while driving normally: a short drop-out
  ///   (< faceLostGraceSec) is ignored; after that the timers reset; WARNING
  ///   after faceLostWarningSec and DROWSY + beep after faceLostDrowsySec.
  DrowsinessState faceLost(double t) {
    if (faceLostSince == null) {
      faceLostSince = t;
      lostWhileRisky =
          headTimer.start != null || eyeTimer.duration(t) >= config.eyeWarningSec;
    }
    final lostSec = t - faceLostSince!;
    final frameDt = lastFrameT == null ? 0.0 : math.min(t - lastFrameT!, 0.2);
    lastFrameT = t;

    if (!calibrated) {
      calibrator.pause();
      state = DrowsinessState.calibrating;
      reason = '';
      reasonCode = GuardReason.none;
      return state;
    }

    if (lostWhileRisky) {
      if (headTimer.start != null && headDirection.isNotEmpty) {
        // We can't see the head now, but it most likely kept going the way
        // it was going when the face left.
        headDirTime[headDirection] = (headDirTime[headDirection] ?? 0.0) + frameDt;
      }
      final headSec = headTimer.start != null ? headTimer.update(true, t) : 0.0;
      final eyeSec = eyeTimer.start != null ? eyeTimer.update(true, t) : 0.0;
      return _setState(_ruleCandidates(eyeSec, headSec, null, t), t,
          note: ' (face out of view)');
    }

    if (lostSec < config.faceLostGraceSec) {
      return state; // the face model missed a few frames: keep everything as is
    }

    for (final timer in [eyeTimer, headTimer, mouthTimer]) {
      if (timer.start != null) {
        timer.finishedDuration = timer.lastTrue! - timer.start!;
        timer.finishedStart = timer.start;
      } else {
        timer.finishedDuration = null;
      }
    }
    _logFinishedEvents(t);
    eyeTimer.reset();
    headTimer.reset();
    mouthTimer.reset();

    final candidates = [const _Candidate(DrowsinessState.alert, '', GuardReason.none, null)];
    final text = 'no face ${pyFixed(lostSec, 1)}s';
    if (lostSec >= config.faceLostDrowsySec) {
      candidates.add(_Candidate(DrowsinessState.drowsy, text, GuardReason.faceLost,
          faceLostSince! + config.faceLostDrowsySec));
    } else if (lostSec >= config.faceLostWarningSec) {
      candidates.add(_Candidate(DrowsinessState.warning, text, GuardReason.faceLost, null));
    }
    return _setState(candidates, t);
  }
}
