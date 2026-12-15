// PhoneLogic: Step 7's PhoneDetector (the pure part: probabilities + time).
// The model itself (phone_detector.dart) belongs to person 1; it hands its
// score here through FrameResult.phoneScore.
import 'dart:collection';
import 'dart:ui' show Rect;

import 'guard_config.dart';
import 'guard_state.dart';
import 'py_round.dart';
import 'sustained_timer.dart';

/// Python: PHONE_OK, PHONE_WARNING, PHONE_ALARM.
enum PhoneState {
  ok('OK'),
  warning('WARNING'),
  alarm('PHONE');

  const PhoneState(this.pythonName);
  final String pythonName;
}

class PhoneLogic {
  PhoneLogic({this.config = const GuardConfig(), DateTime Function()? now})
      : _now = now ?? DateTime.now,
        timer = SustainedTimer(config.phoneGapSec);

  final GuardConfig config;
  final DateTime Function() _now;

  /// (t, prob) of the last phoneSmoothSec.
  final ListQueue<(double, double)> _history = ListQueue();
  final SustainedTimer timer;

  /// Model output averaged over the last phoneSmoothSec.
  double avgProb = 0.0;
  PhoneState state = PhoneState.ok;
  final List<double> alarmLatencies = [];
  final List<GuardEvent> events = [];

  /// Where the phone is (object detector only).
  Rect? box;
  double lastProb = 0.0;

  PhoneState update(double prob, double t) {
    lastProb = prob;
    _history.add((t, prob));
    while (_history.isNotEmpty && t - _history.first.$1 > config.phoneSmoothSec) {
      _history.removeFirst();
    }
    avgProb = pythonSum([for (final (_, p) in _history) p]) / _history.length;

    final sec = timer.update(avgProb >= config.phoneThreshold, t);
    final d = timer.finishedDuration;
    if (d != null && d >= config.phoneSec) {
      final start = timer.finishedStart!;
      events.add(GuardEvent(
        type: GuardEventType.phoneUse,
        startTime: _now().subtract(Duration(microseconds: ((t - start) * 1e6).round())),
        startSec: pyRound(start, 2),
        durationSec: pyRound(d, 2),
      ));
    }

    final old = state;
    if (sec >= config.phoneSec) {
      state = PhoneState.alarm;
    } else if (sec >= config.phoneWarningSec) {
      state = PhoneState.warning;
    } else {
      state = PhoneState.ok;
    }

    if (state == PhoneState.alarm && old != PhoneState.alarm) {
      final ruleTrueAt = timer.start! + config.phoneSec;
      final latency = t - ruleTrueAt;
      alarmLatencies.add(latency > 0.0 ? latency : 0.0);
    }
    return state;
  }

  /// Seconds the phone has been in hand.
  double seconds(double t) => timer.duration(t);

  bool get shouldBeep => state == PhoneState.alarm;
}

/// Python 3.12+ sum() of floats: Neumaier compensated summation. A plain
/// loop can differ in the last bit, and right at the threshold (0.30) that
/// changes the decision.
double pythonSum(Iterable<double> values) {
  var sum = 0.0, c = 0.0;
  for (final x in values) {
    final t = sum + x;
    if (sum.abs() >= x.abs()) {
      c += (sum - t) + x;
    } else {
      c += (x - t) + sum;
    }
    sum = t;
  }
  return (c != 0 && c.isFinite) ? sum + c : sum;
}
