import 'dart:math' as math;

import 'guard_config.dart';

/// What calibration found. [baselineEar] is null when there were not enough
/// samples (calibration failed and the default threshold is used).
class CalibrationResult {
  const CalibrationResult(
      this.earThreshold, this.baselineEar, this.baselinePitch, this.baselineRoll);
  final double earThreshold;
  final double? baselineEar;
  final double baselinePitch, baselineRoll;
}

/// Collects EAR + pitch + roll for calibrationSec and returns the driver's
/// normal values (Step 6).
///
/// Only time spent IN POSITION counts: when the driver leaves the guide
/// (or the face is lost) call [pause], and the progress waits until he is back.
class Calibrator {
  Calibrator([this.config = const GuardConfig()]);

  final GuardConfig config;
  double collectedSec = 0.0;
  double? lastT;
  final List<double> ears = [];
  final List<double> pitches = [];
  final List<double> rolls = [];

  void add(double ear, double? pitch, double? roll, double t) {
    if (lastT != null) {
      collectedSec += math.min(t - lastT!, config.calibrationMaxFrameGap);
    }
    lastT = t;
    ears.add(ear);
    // Skip frames where the head pose failed, so fake 0.0 values do not
    // pull the median.
    if (pitch != null) pitches.add(pitch);
    if (roll != null) rolls.add(roll);
  }

  /// Driver out of position: the time until he is back does not count.
  void pause() => lastT = null;

  /// 0..1
  double progress() => math.min(1.0, collectedSec / config.calibrationSec);

  CalibrationResult result() {
    if (ears.length < config.minCalibrationSamples) {
      return CalibrationResult(config.defaultEarThreshold, null, 0.0, 0.0);
    }
    final baselineEar = median(ears); // the median ignores blinks
    final baselinePitch = pitches.isEmpty ? 0.0 : median(pitches);
    final baselineRoll = rolls.isEmpty ? 0.0 : median(rolls);
    final threshold = math.max(config.minEarThreshold,
        math.min(config.maxEarThreshold, baselineEar * config.earRatio));
    return CalibrationResult(threshold, baselineEar, baselinePitch, baselineRoll);
  }
}

/// Python's statistics.median.
double median(List<double> values) {
  final data = List<double>.of(values)..sort();
  final n = data.length;
  final i = n ~/ 2;
  if (n.isOdd) return data[i];
  return (data[i - 1] + data[i]) / 2;
}
