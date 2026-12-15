import 'package:ai_engine/ai_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('FrameResult without a face', () {
    const r = FrameResult(t: 1.5, width: 480, height: 640);
    expect(r.hasFace, isFalse);
    expect(r.phoneScore, isNull);
  });

  test('FrameResult with the 468 face points', () {
    final r = FrameResult(
      t: 0,
      width: 480,
      height: 640,
      landmarks: List.filled(FrameResult.landmarkCount, Offset.zero),
      phoneScore: 0.8,
    );
    expect(r.hasFace, isTrue);
  });

  test('FrameResult refuses a short landmark list', () {
    expect(
      () => FrameResult(
          t: 0, width: 1, height: 1, landmarks: const [Offset.zero]),
      throwsAssertionError,
    );
  });

  test('event types use the server names, and there is no PERCLOS event', () {
    expect(GuardEventType.values.map((e) => e.apiName),
        ['EYE_CLOSURE', 'HEAD_NOD', 'YAWN', 'PHONE_USE']);
  });

  test('GuardEvent.toJson has the risk_events shape', () {
    final e = GuardEvent(
      type: GuardEventType.headNod,
      startTime: DateTime(2026, 12, 13, 10),
      startSec: 12.0,
      durationSec: 2.6789,
      direction: 'down',
    );
    expect(e.toJson(), {
      'type': 'HEAD_NOD',
      'start_time': '2026-12-13T10:00:00.000',
      'duration_sec': 2.68,
      'direction': 'down',
    });
  });

  test('isAlarm is true only for drowsy, critical and phone', () {
    for (final level in GuardLevel.values) {
      final s = GuardState(t: 0, level: level);
      expect(
          s.isAlarm,
          {GuardLevel.drowsy, GuardLevel.critical, GuardLevel.phone}
              .contains(level),
          reason: level.name);
    }
  });
}
