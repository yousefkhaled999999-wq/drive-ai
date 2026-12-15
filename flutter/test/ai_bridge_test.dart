// ai_bridge.dart with GuardBrain + FakeFrameSource (TEAM_SPLIT.md Phase 2):
//   * the alarm plays by itself, buzzes every 1.5 s, and stops on its own;
//   * events reach TripTimerController with the right types and times;
//   * the trip is saved as a draft after each event (app closed mid-trip).
import 'package:ai_engine/ai_engine.dart';
import 'package:drive_guard_ai/screens/trip_and_monitoring_flow.dart';
import 'package:drive_guard_ai/services/ai_bridge.dart';
import 'package:drive_guard_ai/services/api_service.dart';
import 'package:drive_guard_ai/services/local_prefs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const profile = DriverProfile(
    earThreshold: 0.225, baselineEar: 0.30, baselinePitch: 0.0, baselineRoll: 0.0);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the alarm starts and stops on its own, with the right sound', () async {
    final calls = <String>[];
    final source = FakeFrameSource(FakeScenario.shortTrip, realtime: false);
    final brain = GuardBrain(source);
    final bridge = AiBridge(
      brain,
      playAlarm: (k) async => calls.add('play ${k.name}'),
      stopAlarm: () async => calls.add('stop'),
      vibrate: (_) {},
      recordEvent: (_) {},
      saveDraft: () async {},
    )..attach();

    await brain.start(profile: profile);
    await source.done;
    await bridge.detach();
    await brain.dispose();

    expect(calls, ['play drowsy', 'stop', 'play phone', 'stop', 'play drowsy', 'stop']);
  });

  testWidgets('eyes closed: sound after 2 s, buzz every 1.5 s, silence when eyes open',
      (tester) async {
    var vibrations = 0;
    var playing = false;
    final source = FakeFrameSource(const FakeScenario('eyes 4 s', [
      FakeSegment.normal(3),
      FakeSegment.eyesClosed(4), // 3.0 - 7.0
      FakeSegment.normal(3),
    ]));
    final brain = GuardBrain(source);
    AiBridge(
      brain,
      playAlarm: (_) async => playing = true,
      stopAlarm: () async => playing = false,
      vibrate: (_) => vibrations++,
      recordEvent: (_) {},
      saveDraft: () async {},
    ).attach();
    await brain.start(profile: profile);

    await tester.pump(const Duration(milliseconds: 4900));
    expect(playing, isFalse);
    expect(vibrations, 0);
    await tester.pump(const Duration(milliseconds: 300)); // 5.2 s: drowsy at 5.0
    expect(playing, isTrue);
    expect(vibrations, 1);
    await tester.pump(const Duration(milliseconds: 1400)); // 6.6 s
    expect(vibrations, 2); // again 1.5 s later
    await tester.pump(const Duration(milliseconds: 1400)); // 8.0 s: eyes open
    expect(playing, isFalse);
    await tester.pump(const Duration(seconds: 3));
    expect(vibrations, 2); // no more buzzing
    await brain.dispose();
  });

  test('events go into the trip, and the trip is saved as a draft each time', () async {
    // A trip that is running (TripTimerController.start() needs GPS and the
    // wakelock plugin, so set its fields by hand).
    final started = DateTime.now();
    TripTimerController.startedAt = started;
    TripTimerController.tripId = 'local_test';
    final before = TripTimerController.events.length;

    final source = FakeFrameSource(FakeScenario.shortTrip, realtime: false);
    // The scenario runs much faster than real time, so the wall clock of the
    // events follows the scenario clock instead (listened to before the brain).
    var engineT = 0.0;
    source.frames.listen((f) => engineT = f.t);
    final brain = GuardBrain(source,
        now: () => started.add(Duration(microseconds: (engineT * 1e6).round())));
    final bridge = AiBridge(
      brain,
      playAlarm: (_) async {},
      stopAlarm: () async {},
      vibrate: (_) {},
    )..attach();
    await brain.start(profile: profile);
    await source.done;
    await bridge.detach();
    await brain.dispose();

    final recorded = TripTimerController.events.sublist(before);
    expect(recorded.map((e) => e.type).toList(), ['EYE_CLOSURE', 'PHONE_USE', 'EYE_CLOSURE']);
    expect(recorded[0].severity, RiskLevel.high);
    expect(recorded[1].severity, RiskLevel.medium);
    expect(recorded[0].durationSec, closeTo(2.5, 0.05));
    // The time is when the episode STARTED (4.0 s, 12.5 s, 22.5 s into the trip).
    final at = [for (final e in recorded) e.time!.difference(started).inMilliseconds / 1000];
    expect(at[0], closeTo(4.0, 0.01));
    expect(at[1], closeTo(12.5, 0.3)); // + the 0.5 s phone smoothing
    expect(at[2], closeTo(22.5, 0.01));

    // "App closed in the middle": the history already has the trip + events.
    final trips = await LocalTripStore.getTrips();
    final draft = trips.singleWhere((t) => t.id == 'local_test');
    expect(draft.status, 'ACTIVE');
    expect(draft.startTime, started);
    final saved = await LocalTripStore.getTripEvents('local_test');
    expect(saved.map((e) => e.type).toList(), ['EYE_CLOSURE', 'PHONE_USE', 'EYE_CLOSURE']);
  });

  test('severity of each event type', () {
    expect(AiBridge.severityOf(GuardEventType.eyeClosure), RiskLevel.high);
    expect(AiBridge.severityOf(GuardEventType.headNod), RiskLevel.high);
    expect(AiBridge.severityOf(GuardEventType.phoneUse), RiskLevel.medium);
    expect(AiBridge.severityOf(GuardEventType.yawn), RiskLevel.low);
  });

  test('no trip running: the draft save does nothing', () async {
    TripTimerController.tripId = null;
    await AiBridge.saveTripDraft();
    expect(await LocalTripStore.getTrips(), isEmpty);
  });
}
