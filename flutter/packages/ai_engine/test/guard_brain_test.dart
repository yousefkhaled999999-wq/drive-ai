// GuardBrain on every FakeFrameSource scenario (TEAM_SPLIT.md Phase 2:
// "a test that takes FakeFrameSource and checks GuardState in each scenario").
import 'package:ai_engine/ai_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the fake calibration gives (EAR 0.30 open, head straight).
const profile = DriverProfile(
    earThreshold: 0.225, baselineEar: 0.30, baselinePitch: 0.0, baselineRoll: 0.0);

class Run {
  Run(this.brain, this.states);
  final GuardBrain brain;
  final List<GuardState> states;

  List<GuardEvent> get events => [...brain.detector.events, ...brain.phone.events]
    ..sort((a, b) => a.startSec.compareTo(b.startSec));

  /// The state of the first frame at or after [t].
  GuardState at(double t) => states.firstWhere((s) => s.t >= t - 1e-9);

  /// Time of the first state that matches.
  double firstTime(bool Function(GuardState) test) => states.firstWhere(test).t;
}

Run play(FakeScenario scenario, {DriverProfile? withProfile = profile, String? driverId}) {
  final source = FakeFrameSource(scenario, realtime: false);
  final brain = GuardBrain(source, driverId: driverId);
  if (withProfile != null) {
    brain.detector.loadProfile(withProfile);
  } else {
    brain.recalibrate();
  }
  final states = [for (final f in scenario.frames()) brain.handleFrame(f)];
  return Run(brain, states);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('normal driving is safe, no beep, no events', () {
    final r = play(const FakeScenario('normal', [FakeSegment.normal(10)]));
    expect(r.states.every((s) => s.level == GuardLevel.safe && !s.shouldBeep), isTrue);
    expect(r.states.last.faceFound, isTrue);
    expect(r.states.last.ear, closeTo(0.30, 1e-9));
    expect(r.states.last.pitch, closeTo(0.0, 0.01));
    expect(r.events, isEmpty);
  });

  test('eyes closed: warning at 1 s, drowsy + beep at 2 s, one EYE_CLOSURE', () {
    final r = play(FakeScenario.eyesClosed); // closed from 3.0 to 6.0
    expect(r.at(3.5).level, GuardLevel.safe);
    expect(r.firstTime((s) => s.level == GuardLevel.warning), closeTo(4.0, 0.04));
    final drowsy = r.firstTime((s) => s.level == GuardLevel.drowsy);
    expect(drowsy, closeTo(5.0, 0.04));
    expect(r.at(5.1).shouldBeep, isTrue);
    expect(r.at(5.1).reason, GuardReason.eyesClosed);
    expect(r.at(5.1).eyeClosedSec, closeTo(2.1, 0.04));
    expect(r.states.any((s) => s.level == GuardLevel.critical), isFalse); // < 3.5 s
    // Eyes open again: the alarm stops once the 0.3 s blink gap is over.
    expect(r.at(6.5).level, GuardLevel.safe);
    expect(r.at(6.5).shouldBeep, isFalse);

    expect(r.events, hasLength(1));
    expect(r.events.single.type, GuardEventType.eyeClosure);
    expect(r.events.single.startSec, closeTo(3.0, 0.01));
    expect(r.events.single.durationSec, closeTo(3.0, 0.05));
    expect(r.at(5.1).lastAlarmLatencyMs, lessThan(2000));
  });

  test('head down: warning 1.5 s, drowsy 2.5 s, one HEAD_NOD down', () {
    final r = play(FakeScenario.headDown); // down from 3.0 to 6.5
    expect(r.firstTime((s) => s.level == GuardLevel.warning), closeTo(4.5, 0.04));
    expect(r.firstTime((s) => s.level == GuardLevel.drowsy), closeTo(5.5, 0.04));
    expect(r.at(5.6).reason, GuardReason.headDown);
    expect(r.at(5.6).shouldBeep, isTrue);
    expect(r.at(5.6).pitch, closeTo(30.0, 0.01));
    expect(r.at(8.0).level, GuardLevel.safe);

    expect(r.events, hasLength(1));
    expect(r.events.single.type, GuardEventType.headNod);
    expect(r.events.single.direction, 'down');
    expect(r.events.single.durationSec, closeTo(3.5, 0.05));
  });

  test('3 yawns: 3 YAWN events, then "3 yawns in 5 min" warning, no beep', () {
    final r = play(FakeScenario.threeYawns);
    expect(r.events.map((e) => e.type), everyElement(GuardEventType.yawn));
    expect(r.events, hasLength(3));
    expect(r.at(3.0 + 1.2).reason, GuardReason.yawn);
    expect(r.at(3.0 + 1.2).level, GuardLevel.warning);
    expect(r.states.last.yawnsLast5Min, 3);
    expect(r.states.last.level, GuardLevel.warning);
    expect(r.states.last.reason, GuardReason.manyYawns);
    expect(r.states.any((s) => s.shouldBeep), isFalse);
  });

  test('phone: warning at 1 s, phone + beep at 3 s, one PHONE_USE', () {
    final r = play(FakeScenario.phone); // phone from 3.0 to 7.0
    final warn = r.firstTime((s) => s.level == GuardLevel.warning);
    expect(warn, inInclusiveRange(4.0, 4.3)); // + the 0.5 s smoothing
    expect(r.at(warn).reason, GuardReason.phone);
    final alarm = r.firstTime((s) => s.level == GuardLevel.phone);
    expect(alarm, inInclusiveRange(6.0, 6.3));
    expect(r.at(alarm).shouldBeep, isTrue);
    expect(r.at(alarm).phoneBox, isNotNull);
    expect(r.at(alarm).phoneSec, greaterThanOrEqualTo(3.0));
    expect(r.at(9.0).level, GuardLevel.safe);
    expect(r.at(9.0).shouldBeep, isFalse);

    expect(r.events, hasLength(1));
    expect(r.events.single.type, GuardEventType.phoneUse);
    expect(r.events.single.durationSec, closeTo(4.0, 0.3));
  });

  test('face out of view while driving normally: warning 2 s, drowsy 5 s, no event', () {
    final r = play(FakeScenario.faceOut); // no face from 3.0 to 9.0
    expect(r.at(3.3).level, GuardLevel.safe); // short drop-outs are ignored
    expect(r.at(3.3).faceFound, isFalse);
    expect(r.at(3.3).ear, isNull);
    expect(r.firstTime((s) => s.level == GuardLevel.warning), closeTo(5.0, 0.04));
    expect(r.at(5.1).reason, GuardReason.faceLost);
    expect(r.firstTime((s) => s.level == GuardLevel.drowsy), closeTo(8.0, 0.04));
    expect(r.at(8.1).shouldBeep, isTrue);
    expect(r.at(9.5).level, GuardLevel.safe);
    expect(r.at(9.5).faceFound, isTrue);
    expect(r.events, isEmpty);
  });

  test('drowsy beats phone, phone beats warning', () {
    final r = play(const FakeScenario('both', [
      FakeSegment.normal(2),
      FakeSegment(5, ear: FakeSegment.closedEar, phone: 0.9),
      FakeSegment.normal(2),
    ])); // both from 2.0
    expect(r.at(3.5).level, GuardLevel.warning); // eyes 1.5 s; phone 1.5 s
    expect(r.at(4.5).level, GuardLevel.drowsy); // eyes 2.5 s beats phone warning
    expect(r.at(5.3).level, GuardLevel.drowsy); // drowsy beats the phone alarm
    expect(r.at(6.0).level, GuardLevel.critical); // eyes 4 s
    expect(r.at(6.0).shouldBeep, isTrue);
  });

  test('short trip: 2 eye closures and 1 phone, in order', () {
    final r = play(FakeScenario.shortTrip);
    expect(r.events.map((e) => e.type).toList(), [
      GuardEventType.eyeClosure,
      GuardEventType.phoneUse,
      GuardEventType.eyeClosure,
    ]);
    expect(r.events[0].startSec, closeTo(4.0, 0.01));
    expect(r.events[0].durationSec, closeTo(2.5, 0.05));
    expect(r.events[2].durationSec, closeTo(3.0, 0.05));
  });

  group('calibration', () {
    test('hints, then progress only in position, then the profile is saved', () async {
      final r = play(FakeScenario.calibration, withProfile: null, driverId: 'd1');
      // 0.0 - 1.5: too far
      expect(r.at(0.5).level, GuardLevel.calibrating);
      expect(r.at(0.5).calibrationStatus, CalibrationStatus.inProgress);
      expect(r.at(0.5).inPosition, isFalse);
      expect(r.at(0.5).positionHints, contains('Move closer to the camera'));
      expect(r.at(0.5).calibrationProgress, 0.0);
      // 1.5 - 2.0: no face
      expect(r.at(1.7).positionHints, ['Put your face inside the oval']);
      // 2.0 - 3.0: head down 18 deg
      expect(r.at(2.5).positionHints, contains('Raise your head'));
      expect(r.at(2.9).calibrationProgress, 0.0);
      // 3.0 - 9.0: in position; 5 s later it is done
      expect(r.at(3.5).inPosition, isTrue);
      expect(r.at(3.5).positionHints, isEmpty);
      expect(r.at(5.5).calibrationProgress, closeTo(0.5, 0.02));
      expect(r.states.any((s) => s.shouldBeep), isFalse);
      final done = r.firstTime((s) => s.calibrationStatus == CalibrationStatus.succeeded);
      expect(done, closeTo(8.0, 0.04));
      expect(r.at(done).level, GuardLevel.safe);
      expect(r.at(done).calibrationProgress, 1.0);

      await r.brain.profileSaved;
      final saved = await const DriverProfileStore().load('d1');
      expect(saved, isNotNull);
      expect(saved!.baselineEar, closeTo(0.30, 1e-4));
      expect(saved.earThreshold, closeTo(0.225, 1e-4));
      expect(saved.driverId, 'd1');
      expect(r.brain.profile, saved);
    });

    test('the phone does not beep during calibration', () {
      final r = play(
          const FakeScenario('phone while calibrating', [FakeSegment.phone(4.5)]),
          withProfile: null);
      expect(r.states.every((s) => s.level == GuardLevel.calibrating), isTrue);
      expect(r.states.any((s) => s.shouldBeep), isFalse);
    });
  });

  group('start / stop with the stream', () {
    test('events come on the stream, the saved profile is used', () async {
      await const DriverProfileStore().save('d2', profile);
      final source = FakeFrameSource(FakeScenario.shortTrip, realtime: false);
      final brain = GuardBrain(source, driverId: 'd2');
      final events = <GuardEvent>[];
      final states = <GuardState>[];
      brain.events.listen(events.add);
      brain.states.listen(states.add);

      await brain.start();
      await source.done;
      await brain.stop();

      expect(states, hasLength((FakeScenario.shortTrip.seconds * 30).round())); // 29.5 s
      expect(states.first.calibrationStatus, CalibrationStatus.notNeeded);
      expect(events.map((e) => e.type).toList(), [
        GuardEventType.eyeClosure,
        GuardEventType.phoneUse,
        GuardEventType.eyeClosure,
      ]);
      expect(brain.isRunning, isFalse);
      expect(brain.controller, isNull);
      await brain.dispose();
    });

    test('calibration mode calibrates even with a profile', () async {
      final source = FakeFrameSource(FakeScenario.calibration, realtime: false);
      final brain = GuardBrain(source);
      final states = <GuardState>[];
      brain.states.listen(states.add);
      await brain.start(profile: profile, mode: GuardMode.calibration);
      await source.done;
      expect(states.first.level, GuardLevel.calibrating);
      expect(states.last.calibrationStatus, CalibrationStatus.succeeded);
      await brain.dispose();
    });

    test('no profile and no saved one: calibrates first', () async {
      final source = FakeFrameSource(FakeScenario.eyesClosed, realtime: false);
      final brain = GuardBrain(source, driverId: 'nobody');
      final states = <GuardState>[];
      brain.states.listen(states.add);
      await brain.start();
      await source.done;
      expect(states.first.calibrationStatus, CalibrationStatus.inProgress);
      await brain.dispose();
    });
  });
}
