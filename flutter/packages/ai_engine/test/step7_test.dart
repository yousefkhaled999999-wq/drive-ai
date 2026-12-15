// test_step7.py in Dart: the phone logic fed fake probabilities at 30 FPS.
// (Checks 8-10 of the Python file test the model input and the .tflite files:
// that is phone_detector.dart, person 1.)
import 'package:ai_engine/ai_engine.dart';
import 'package:flutter_test/flutter_test.dart';

const fps = 30;

/// pairs: (seconds, prob). Returns the time after the last frame.
double feed(PhoneLogic d, List<(double, double)> pairs, {double t0 = 0.0}) {
  var t = t0;
  for (final (sec, p) in pairs) {
    for (var i = 0; i < (sec * fps).toInt(); i++) {
      d.update(p, t);
      t += 1 / fps;
    }
  }
  return t;
}

void main() {
  test('1. no phone stays OK', () {
    final d = PhoneLogic();
    feed(d, [(5, 0.1)]);
    expect(d.state, PhoneState.ok);
    expect(d.events, isEmpty);
  });

  test('2. phone 1.5 s -> WARNING, no beep', () {
    final d = PhoneLogic();
    feed(d, [(1.6, 0.9)]);
    expect(d.state, PhoneState.warning);
    expect(d.shouldBeep, isFalse);
  });

  group('3-4. phone 4 s', () {
    final d = PhoneLogic();
    feed(d, [(4, 0.9)]);
    test('-> PHONE alarm + beep', () {
      expect(d.state, PhoneState.alarm);
      expect(d.shouldBeep, isTrue);
    });
    test('alarm latency < 2 s', () {
      expect(d.alarmLatencies, isNotEmpty);
      expect(d.alarmLatencies.reduce((a, b) => a > b ? a : b), lessThan(2.0));
    });

    test('PHONE_USE event logged when the phone goes away', () {
      feed(d, [(2, 0.05)], t0: 4.0);
      expect(d.events, hasLength(1));
      expect(d.events.single.type, GuardEventType.phoneUse);
      expect(d.events.single.toJson()['type'], 'PHONE_USE');
    });
    test('event duration ~4 s', () {
      expect(d.events.single.durationSec, inInclusiveRange(3.5, 4.5));
    });
    test('back to OK after phone down', () {
      expect(d.state, PhoneState.ok);
    });
  });

  test('5. short phone glance (2 s) -> no event', () {
    final d = PhoneLogic();
    feed(d, [(2, 0.9), (2, 0.05)]);
    expect(d.events, isEmpty);
  });

  test('6. single noisy frame ignored', () {
    final d = PhoneLogic();
    feed(d, [(1, 0.1), (1 / fps, 0.99), (1, 0.1)]);
    expect(d.state, PhoneState.ok);
    expect(d.seconds(2.0), 0.0);
  });

  test('7. short dropout does not reset the timer', () {
    final d = PhoneLogic();
    feed(d, [(2, 0.9), (2 / fps, 0.0), (1.5, 0.9)]);
    expect(d.state, PhoneState.alarm);
  });

  // ---- more than Python ----
  test('company_settings.phone_sec = 5 -> no alarm at 4 s', () {
    final d = PhoneLogic(config: const GuardConfig().withCompanySettings(phoneSec: 5));
    feed(d, [(4, 0.9)]);
    expect(d.state, PhoneState.warning);
    feed(d, [(1.2, 0.9)], t0: 4.0);
    expect(d.state, PhoneState.alarm);
  });

  test('event start time: engine clock and wall clock', () {
    // A fake wall clock that moves with the engine clock.
    final base = DateTime(2026, 12, 13, 10);
    var t = 0.0;
    final d = PhoneLogic(now: () => base.add(Duration(microseconds: (t * 1e6).round())));
    for (final (sec, p) in [(1.0, 0.0), (4.0, 0.9), (1.0, 0.0)]) {
      for (var i = 0; i < (sec * fps).toInt(); i++) {
        d.update(p, t);
        t += 1 / fps;
      }
    }
    final e = d.events.single;
    // The 0.5 s average needs a few phone frames to pass 0.30.
    expect(e.startSec, inInclusiveRange(1.0, 1.2));
    final wallStart = e.startTime.difference(base).inMicroseconds / 1e6;
    expect(wallStart, closeTo(e.startSec, 0.01));
  });

  test('Python sum(): compensated, not a plain loop', () {
    expect(pythonSum([0.1, 0.2, 0.3]), 0.6); // a plain loop gives 0.6000000000000001
    expect(pythonSum([]), 0.0);
  });

  test('the default threshold is the efficientdet one (0.30)', () {
    final d = PhoneLogic();
    feed(d, [(4, 0.31)]);
    expect(d.state, PhoneState.alarm);
    final d2 = PhoneLogic();
    feed(d2, [(4, 0.29)]);
    expect(d2.state, PhoneState.ok);
  });
}
