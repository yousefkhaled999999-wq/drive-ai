// Shared helpers for the tests: the same fake inputs as test_step6.py.
import 'package:ai_engine/ai_engine.dart';

const double openEar = 0.30, closedEar = 0.10;

/// Python's int(round(x)): an exact .5 goes to the even number.
int pyRoundInt(double x) {
  final down = x.floorToDouble();
  final diff = x - down;
  if (diff == 0.5) return down.toInt().isEven ? down.toInt() : down.toInt() + 1;
  return x.round();
}

/// Detector after 5 s of normal driving (eyes open, head straight).
(DrowsinessDetector, double) calibratedDetector({double t0 = 0.0, int fps = 30}) {
  final det = DrowsinessDetector();
  var t = t0;
  while (det.state == DrowsinessState.calibrating) {
    det.update(openEar, 0.05, 0.0, t);
    t += 1.0 / fps;
  }
  return (det, t);
}

/// Feed the same values for [seconds]. Returns (new time, states seen).
(double, List<DrowsinessState>) run(
  DrowsinessDetector det,
  double t,
  double seconds, {
  double ear = openEar,
  double mar = 0.05,
  double? pitch = 0.0,
  double? roll = 0.0,
  int fps = 30,
}) {
  final states = <DrowsinessState>[];
  for (var i = 0; i < pyRoundInt(seconds * fps); i++) {
    states.add(det.update(ear, mar, pitch, t, roll: roll));
    t += 1.0 / fps;
  }
  return (t, states);
}

/// Face gone for [frames] frames. Returns (new time, states seen).
(double, List<DrowsinessState>) lose(DrowsinessDetector det, double t, int frames,
    {int fps = 30}) {
  final states = <DrowsinessState>[];
  for (var i = 0; i < frames; i++) {
    states.add(det.faceLost(t));
    t += 1.0 / fps;
  }
  return (t, states);
}
