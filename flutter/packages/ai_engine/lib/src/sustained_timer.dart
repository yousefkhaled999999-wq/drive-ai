/// Measures how long a condition has been true, in seconds (Step 6).
///
/// Short interruptions (shorter than [gapSec]) are ignored, so a quick eye
/// flicker in the middle of a long closure does NOT restart the count.
class SustainedTimer {
  SustainedTimer(this.gapSec);

  final double gapSec;

  /// When the current episode started, or null when there is none.
  double? start;
  double? lastTrue;

  /// Set for ONE update when an episode ends (else null).
  double? finishedDuration;
  double? finishedStart;

  /// Condition true on the last update (false = in a gap).
  bool active = false;

  double update(bool isActive, double t) {
    finishedDuration = null;
    finishedStart = null;
    active = isActive;
    if (isActive) {
      start ??= t;
      lastTrue = t;
    } else if (start != null && t - lastTrue! >= gapSec) {
      finishedDuration = lastTrue! - start!;
      finishedStart = start;
      start = null;
      lastTrue = null;
    }
    return duration(t);
  }

  /// Seconds the condition has been true. During a short gap (eyes open for
  /// a moment) the count is FROZEN, not growing: otherwise a 1.8 s closure
  /// would reach 2.0 s while the eyes are already open and fire a false
  /// alarm. If the condition comes back within gapSec, the count continues.
  double duration(double t) {
    if (start == null) return 0.0;
    return (active ? t : lastTrue!) - start!;
  }

  void reset() {
    start = null;
    lastTrue = null;
    finishedDuration = null;
    finishedStart = null;
    active = false;
  }
}
