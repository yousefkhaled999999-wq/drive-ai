// test_step6.py in Dart: the same fake inputs, the same checks.
// Not ported (they test drawing / sound that the app does itself):
// the alarm WAV, FaceLock, draw_face_box, colors and labels.
import 'dart:convert';
import 'dart:ui' show Offset, Rect;

import 'package:ai_engine/ai_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

const alert = DrowsinessState.alert;
const warning = DrowsinessState.warning;
const drowsy = DrowsinessState.drowsy;
const critical = DrowsinessState.critical;
const calibrating = DrowsinessState.calibrating;

void main() {
  group('calibration', () {
    test('threshold = 0.75 x normal EAR (0.30 -> 0.225)', () {
      final (det, _) = calibratedDetector();
      expect(det.earThreshold, closeTo(0.225, 1e-6));
    });

    test('small-eyed driver is not flagged', () {
      final det = DrowsinessDetector();
      var t = 0.0;
      while (det.state == calibrating) {
        det.update(0.20, 0.05, 0.0, t);
        t += 1 / 30;
      }
      final (_, states) = run(det, t, 3.0, ear: 0.20);
      expect(states.toSet(), {alert});
    });

    test('failed head-pose frames are skipped (normal pitch 10, roll 5)', () {
      final det = DrowsinessDetector();
      var t = 0.0;
      var i = 0;
      while (det.state == calibrating) {
        final ok = i.isEven; // the head pose fails on half the frames
        det.update(openEar, 0.05, ok ? 10.0 : null, t, roll: ok ? 5.0 : null);
        t += 1 / 30;
        i++;
      }
      expect(det.baselinePitch, 10.0);
      expect(det.baselineRoll, 5.0);
    });
  });

  test('blinks: normal blinking stays ALERT', () {
    var (det, t) = calibratedDetector();
    final seen = <DrowsinessState>[];
    for (var i = 0; i < 10; i++) {
      final (t1, s1) = run(det, t, 0.15, ear: closedEar);
      final (t2, s2) = run(det, t1, 2.0);
      t = t2;
      seen
        ..addAll(s1)
        ..addAll(s2);
    }
    expect(seen.toSet(), {alert});
  });

  group('eye closure', () {
    var (det, t) = calibratedDetector();
    final start = t;

    test('eyes closed 1.5 s -> WARNING, no beep', () {
      final (t1, states) = run(det, t, 1.5, ear: closedEar);
      t = t1;
      expect(states.last, warning);
      expect(det.shouldBeep, isFalse);
    });
    test('eyes closed 2.0 s -> DROWSY + beep, on time', () {
      final (t1, states) = run(det, t, 0.6, ear: closedEar);
      t = t1;
      expect(states, contains(drowsy));
      final firstDrowsy = start + (1.5 * 30 + states.indexOf(drowsy)) / 30;
      expect((firstDrowsy - start - 2.0).abs(), lessThanOrEqualTo(1 / 30 + 1e-9));
      expect(det.shouldBeep, isTrue);
      expect(det.reasonCode, GuardReason.eyesClosed);
    });
    test('alarm latency < 2000 ms', () {
      expect(det.alarmLatencies.last, lessThan(2.0));
    });
    test('eyes closed 3.6 s -> CRITICAL', () {
      final (t1, states) = run(det, t, 1.5, ear: closedEar);
      t = t1;
      expect(states.last, critical);
    });
    test('saved as one EYE_CLOSURE event with its duration', () {
      run(det, t, 1.0);
      expect(det.events.last.type, GuardEventType.eyeClosure);
      expect(det.events.last.durationSec, closeTo(3.6, 0.1));
    });
  });

  test('15 FPS: still DROWSY after ~2 s (seconds, not frames)', () {
    final (det, t) = calibratedDetector(fps: 15);
    final (_, states) = run(det, t, 2.1, ear: closedEar, fps: 15);
    expect(states.last, drowsy);
  });

  group('short gaps', () {
    test('1.5 s + 0.1 s open + 0.6 s still counts as one 2.2 s closure -> DROWSY', () {
      var (det, t) = calibratedDetector();
      (t, _) = run(det, t, 1.5, ear: closedEar);
      (t, _) = run(det, t, 0.1, ear: openEar);
      final (_, states) = run(det, t, 0.6, ear: closedEar);
      expect(states.last, drowsy);
    });

    test('closed 1.8 s then open -> NO alarm while the eyes are open (count frozen)', () {
      var (det, t) = calibratedDetector();
      (t, _) = run(det, t, 1.8, ear: closedEar);
      final (_, states) = run(det, t, 1.0);
      expect(states, isNot(contains(drowsy)));
      expect(det.alarmLatencies, isEmpty);
    });

    test('head down 3.8 s then up -> no CRITICAL while the head is already up', () {
      var (det, t) = calibratedDetector();
      (t, _) = run(det, t, 3.8, pitch: 30.0);
      final (_, states) = run(det, t, 1.0);
      expect(states, isNot(contains(critical)));
    });

    test('a real opening (1 s) does reset the timer', () {
      var (det, t) = calibratedDetector();
      (t, _) = run(det, t, 1.5, ear: closedEar);
      (t, _) = run(det, t, 1.0, ear: openEar);
      final (_, states) = run(det, t, 0.6, ear: closedEar);
      expect(states.last, alert);
    });
  });

  group('PERCLOS', () {
    var (det, t) = calibratedDetector();
    // 1.2 s closed + 1.8 s open, again and again = 40% closed, never 2 s in a row
    final states = <DrowsinessState>[];
    for (var i = 0; i < 20; i++) {
      final (t1, s1) = run(det, t, 1.2, ear: closedEar);
      final (t2, s2) = run(det, t1, 1.8);
      t = t2;
      states
        ..addAll(s1)
        ..addAll(s2);
    }
    test('40% closed with no long closure -> DROWSY', () {
      expect(det.state, drowsy);
      expect(det.reason, contains('PERCLOS'));
      expect(det.reasonCode, GuardReason.perclos);
    });
    test('waits for 30 s of history before deciding', () {
      expect(states.sublist(0, 25 * 30), isNot(contains(drowsy)));
    });
  });

  group('PERCLOS alarm does not repeat', () {
    var (det, t) = calibratedDetector();
    final before = det.alarmLatencies.length;
    // ~31% closed for 60 s, then ~28%: goes around 30% but stays above 25%
    for (final (closed, opened, n) in [(1.25, 2.75, 15), (1.1, 2.9, 15)]) {
      for (var i = 0; i < n; i++) {
        (t, _) = run(det, t, closed, ear: closedEar);
        (t, _) = run(det, t, opened);
      }
    }
    test('PERCLOS around 30% fires the alarm ONCE', () {
      expect(det.alarmLatencies.length - before, 1);
    });
    test('PERCLOS 28% (above 25%) -> still DROWSY', () {
      expect(det.state, drowsy);
      expect(det.reason, contains('PERCLOS'));
    });
    test('PERCLOS under 25% -> alarm off', () {
      final (_, states) = run(det, t, 40.0);
      expect(states.last, isNot(drowsy));
    });
  });

  group('yawns', () {
    var (det, t) = calibratedDetector();
    test('talking / short mouth opening (0.6 s) is not a yawn', () {
      (t, _) = run(det, t, 0.6, mar: 0.8);
      (t, _) = run(det, t, 2.0);
      expect(det.yawnTimes, isEmpty);
    });
    test('one yawn shows WARNING right away (after 1 s)', () {
      final (t1, states) = run(det, t, 1.1, mar: 0.8);
      t = t1;
      expect(states.last, warning);
      expect(det.reason, 'yawn');
      expect(det.reasonCode, GuardReason.yawn);
    });
    test('single yawn WARNING clears after 3 s', () {
      final (t1, states) = run(det, t, 3.5);
      t = t1;
      expect(states.last, alert);
    });
    test('3+ yawns in 5 min -> WARNING stays on', () {
      (t, _) = run(det, t, 20.0);
      for (var i = 0; i < 3; i++) {
        (t, _) = run(det, t, 2.5, mar: 0.8);
        (t, _) = run(det, t, 20.0);
      }
      expect(det.state, warning);
      expect(det.reason, contains('yawns in 5 min'));
      expect(det.reasonCode, GuardReason.manyYawns);
    });
    test('yawns saved as YAWN events', () {
      expect(det.events.where((e) => e.type == GuardEventType.yawn), hasLength(4));
    });
    test('yawns older than 5 min are forgotten', () {
      run(det, t, 301.0);
      expect(det.state, alert);
    });
  });

  group('head direction', () {
    test('head DOWN 30 deg for 3 s -> DROWSY', () {
      final (det, t) = calibratedDetector();
      final (_, states) = run(det, t, 3.0, pitch: 30.0);
      expect(states.last, drowsy);
      expect(det.reasonCode, GuardReason.headDown);
    });
    test('head BACK 30 deg for 3 s -> DROWSY', () {
      final (det, t) = calibratedDetector();
      final (_, states) = run(det, t, 3.0, pitch: -30.0);
      expect(states.last, drowsy);
      expect(det.reason, contains('back'));
      expect(det.reasonCode, GuardReason.headBack);
    });
    test('head on the SIDE (roll 35) for 3 s -> DROWSY', () {
      final (det, t) = calibratedDetector();
      final (_, states) = run(det, t, 3.0, roll: 35.0);
      expect(states.last, drowsy);
      expect(det.reason, contains('side'));
      expect(det.reasonCode, GuardReason.headSide);
    });
    test('head on the OTHER side (roll -35) -> DROWSY', () {
      final (det, t) = calibratedDetector();
      final (_, states) = run(det, t, 3.0, roll: -35.0);
      expect(states.last, drowsy);
    });
    test('small normal head movement (10 up, 15 side) -> stays ALERT', () {
      final (det, t) = calibratedDetector();
      final (_, states) = run(det, t, 5.0, pitch: -10.0, roll: 15.0);
      expect(states.toSet(), {alert});
    });
  });

  group('HEAD_NOD event direction', () {
    test("keeps the main direction ('to the side'), not the last one ('back')", () {
      var (det, t) = calibratedDetector();
      (t, _) = run(det, t, 5.0, roll: 35.0);
      (t, _) = run(det, t, 1.0, pitch: -30.0);
      (t, _) = run(det, t, 1.0);
      expect(det.events.last.type, GuardEventType.headNod);
      expect(det.events.last.direction, 'to the side');
      (t, _) = run(det, t, 3.0, pitch: 30.0);
      (t, _) = run(det, t, 1.0);
      expect(det.events.last.direction, 'down', reason: 'next head episode starts fresh');
    });

    test('out-of-view time counts for the direction the head was going', () {
      var (det, t) = calibratedDetector();
      (t, _) = run(det, t, 2.0, roll: 35.0);
      (t, _) = lose(det, t, 10 * 30);
      (t, _) = run(det, t, 3.0, pitch: -30.0);
      (t, _) = run(det, t, 1.0);
      expect(det.events.last.type, GuardEventType.headNod);
      expect(det.events.last.direction, 'to the side');
      expect(det.events.last.durationSec, greaterThan(14));
    });
  });

  group('face lost', () {
    test('3 missed frames do NOT reset a long eye closure -> DROWSY', () {
      var (det, t) = calibratedDetector();
      (t, _) = run(det, t, 1.5, ear: closedEar);
      (t, _) = lose(det, t, 3);
      final (_, states) = run(det, t, 0.6, ear: closedEar);
      expect(states.last, drowsy);
    });

    group('normal driving, then the face disappears for 6 s', () {
      var (det, t) = calibratedDetector();
      (t, _) = run(det, t, 1.0);
      final (t1, states) = lose(det, t, 6 * 30);
      t = t1;
      test('gone 1.9 s -> still ALERT', () => expect(states[(1.9 * 30).toInt()], alert));
      test("gone 2.5 s -> WARNING 'no face', no beep",
          () => expect(states[(2.5 * 30).toInt()], warning));
      test('gone 5 s+ -> DROWSY + beep', () {
        expect(states.last, drowsy);
        expect(det.shouldBeep, isTrue);
        expect(det.reason, contains('no face'));
        expect(det.reasonCode, GuardReason.faceLost);
        expect(det.faceOutOfView, isFalse);
      });
      test('face back with eyes open -> ALERT', () {
        final (_, s) = run(det, t, 0.5);
        expect(s.last, alert);
      });
    });
  });

  group('head falls out of view', () {
    var (det, t) = calibratedDetector();
    (t, _) = run(det, t, 1.0, pitch: 30.0);
    final (t1, states) = lose(det, t, (3.5 * 30).toInt());
    t = t1;
    test('-> DROWSY + beep at 2.5 s (the alarm does NOT disappear)', () {
      expect(states[(1.6 * 30).toInt()], drowsy);
      expect(det.shouldBeep, isTrue);
      expect(det.faceOutOfView, isTrue);
    });
    test('-> CRITICAL at 4 s', () {
      expect(states.last, critical);
      expect(det.reason, contains('head down'));
      expect(det.reason, contains('out of view'));
    });
    test('saved as one HEAD_NOD event (down) including the out-of-view time', () {
      run(det, t, 1.0);
      expect(det.events.last.type, GuardEventType.headNod);
      expect(det.events.last.direction, 'down');
      expect(det.events.last.durationSec, greaterThanOrEqualTo(4.4));
    });

    test('eyes closed, then face out of view -> CRITICAL at 3.5 s', () {
      var (det, t) = calibratedDetector();
      (t, _) = run(det, t, 2.5, ear: closedEar);
      final (_, s) = lose(det, t, (1.5 * 30).toInt());
      expect(s.last, critical);
    });
  });

  test("the alarm reason says '(face out of view)'", () {
    // Python checks the printed "ALARM DROWSY: head down ... (face out of view)" line.
    var (det, t) = calibratedDetector();
    (t, _) = run(det, t, 1.0, pitch: 30.0);
    String? alarmReason;
    for (var i = 0; i < 2 * 30; i++) {
      final before = det.alarmLatencies.length;
      det.faceLost(t);
      if (det.alarmLatencies.length > before) alarmReason ??= det.reason;
      t += 1 / 30;
    }
    expect(det.state, drowsy);
    expect(alarmReason, startsWith('head down'));
    expect(alarmReason, endsWith('(face out of view)'));
  });

  group('position guide', () {
    const w = 640, h = 480;
    const good = Rect.fromLTRB(230, 110, 410, 322); // width 28%, center (0.5, 0.45)
    test('centered, right size, head straight -> in position',
        () => expect(checkPosition(good, w, h, 2.0, 3.0, 1.0), isEmpty));
    test("face too small -> 'Move closer'", () {
      expect(checkPosition(const Rect.fromLTRB(290, 170, 350, 250), w, h, 0, 0, 0),
          contains('Move closer to the camera'));
    });
    test("face too big -> 'Move back'", () {
      expect(checkPosition(const Rect.fromLTRB(100, 0, 540, 430), w, h, 0, 0, 0),
          contains('Move back from the camera'));
    });
    test("face on the left of the screen -> 'Move right'", () {
      expect(checkPosition(const Rect.fromLTRB(40, 110, 220, 322), w, h, 0, 0, 0),
          contains('Move right'));
    });
    test("looking down 15 deg -> 'Raise your head'",
        () => expect(checkPosition(good, w, h, 15.5, 0, 0), ['Raise your head']));
    test('head tilted / turned -> straighten + look at the camera', () {
      expect(checkPosition(good, w, h, 0, 20, 12),
          ['Keep your head straight', 'Look straight at the camera']);
    });
    test('no head pose -> look at the camera', () {
      expect(checkPosition(good, w, h, null, null, null), ['Look straight at the camera']);
    });
    test('every hint is in allPositionHints (for the Arabic translations)', () {
      final boxes = [
        good,
        const Rect.fromLTRB(290, 170, 350, 250),
        const Rect.fromLTRB(100, 0, 540, 430),
        const Rect.fromLTRB(40, 110, 220, 322),
        const Rect.fromLTRB(420, 300, 600, 470),
        const Rect.fromLTRB(230, 0, 410, 100),
      ];
      for (final b in boxes) {
        for (final pose in [
          [0.0, 0.0, 0.0], [20.0, 20.0, 12.0], [-20.0, 0.0, 0.0], [null, null, null]
        ]) {
          for (final hint in checkPosition(b, w, h, pose[0], pose[1], pose[2])) {
            expect(allPositionHints, contains(hint));
          }
        }
      }
    });

    group('calibration pauses while out of position', () {
      final det = DrowsinessDetector();
      var t = 0.0;
      late DrowsinessState state;
      for (var i = 0; i < 3 * 30; i++) {
        det.update(openEar, 0.05, 0.0, t, roll: 0.0, inPosition: true);
        t += 1 / 30;
      }
      for (var i = 0; i < 10 * 30; i++) {
        state = det.update(openEar, 0.05, 0.0, t, roll: 0.0, inPosition: false);
        t += 1 / 30;
      }
      test('no progress, still CALIBRATING', () {
        expect(state, calibrating);
        expect(det.calibrator.progress(), closeTo(0.6, 0.02));
      });
      test('finishes after 5 s IN position in total', () {
        for (var i = 0; i < (2.2 * 30).toInt(); i++) {
          state = det.update(openEar, 0.05, 0.0, t, roll: 0.0, inPosition: true);
          t += 1 / 30;
        }
        expect(state, alert);
      });
    });
  });

  group('driver profile', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));
    const store = DriverProfileStore();

    test('no profile yet -> load returns null (first-time calibration)', () async {
      expect(await store.load('ahmed'), isNull);
    });

    test('saved and loaded back with the same values', () async {
      final (det, _) = calibratedDetector();
      final profile = det.profile()!;
      await store.save('ahmed', profile, now: DateTime(2026, 11, 23, 16, 48, 16));
      final loaded = (await store.load('ahmed'))!;
      expect(loaded.earThreshold, profile.earThreshold);
      expect(loaded.baselinePitch, profile.baselinePitch);
      expect(loaded.calibratedAt, '2026-11-23T16:48:16');
      expect(loaded.driverId, 'ahmed');
    });

    test('broken saved value -> null (calibrate again, no crash)', () async {
      SharedPreferences.setMockInitialValues(
          {DriverProfileStore.keyFor('broken'): '{not json'});
      expect(await store.load('broken'), isNull);
      SharedPreferences.setMockInitialValues(
          {DriverProfileStore.keyFor('broken'): '{"ear_threshold": 0.2}'});
      expect(await store.load('broken'), isNull);
    });

    test('reads the Python profile file as it is (driver_1.json)', () {
      final p = DriverProfile.fromJson(jsonDecode('''{
        "ear_threshold": 0.2311, "baseline_ear": 0.3081, "baseline_pitch": 3.9,
        "baseline_roll": 0.57, "driver_id": "driver_1", "calibrated_at": "2026-11-23T16:48:16"}'''))!;
      expect(p.earThreshold, 0.2311);
      expect(p.toJson()['calibrated_at'], '2026-11-23T16:48:16');
    });

    test('loaded profile: no calibration, detection works from the first frame', () {
      final det2 = DrowsinessDetector()
        ..loadProfile(const DriverProfile(
            earThreshold: 0.225, baselineEar: 0.3, baselinePitch: 0, baselineRoll: 0));
      final (_, states) = run(det2, 100.0, 2.5, ear: closedEar);
      expect(states.first, alert);
      expect(states.last, drowsy);
    });

    test('failed calibration -> nothing to save', () {
      final failed = DrowsinessDetector();
      for (var i = 0; i < 27; i++) {
        failed.update(openEar, 0.05, 0.0, i * 0.6); // very slow camera: 27 frames (< 30)
      }
      expect(failed.calibrated, isTrue);
      expect(failed.calibrationFailed, isTrue);
      expect(failed.profile(), isNull);
    });
  });

  test('recalibrate keeps events and alarm latencies', () {
    var (det, t) = calibratedDetector();
    (t, _) = run(det, t, 2.5, ear: closedEar);
    (t, _) = run(det, t, 1.0);
    det.recalibrate();
    expect(det.events, hasLength(1));
    expect(det.alarmLatencies, hasLength(1));
    expect(det.state, calibrating);
  });

  group('MAR and EAR math', () {
    List<Offset> pts(List<List<double>> xy) => [for (final p in xy) Offset(p[0], p[1])];
    test('MAR: closed mouth ~0.03', () {
      final closed = pts([[0, 0], [60, 0], [15, -1], [15, 1], [30, -1], [30, 1], [45, -1], [45, 1]]);
      expect(mouthAspectRatio(closed), lessThan(0.1));
    });
    test('MAR: yawn > 0.6', () {
      final yawn = pts([[0, 0], [60, 0], [15, -20], [15, 20], [30, -25], [30, 25], [45, -20], [45, 20]]);
      expect(mouthAspectRatio(yawn), greaterThan(0.6));
    });
    test('EAR: open eye ~0.27', () {
      final eye = pts([[0, 0], [10, -4], [20, -4], [30, 0], [20, 4], [10, 4]]);
      expect(eyeAspectRatio(eye), closeTo(8 / 30, 1e-6));
    });
    test('zero width -> 0, no division by zero', () {
      expect(eyeAspectRatio(List.filled(6, Offset.zero)), 0.0);
      expect(mouthAspectRatio(List.filled(8, Offset.zero)), 0.0);
    });
    test('from all 468 points: picks the right indices', () {
      final lm = List<Offset>.filled(468, const Offset(1, 1), growable: false).toList();
      final eye = pts([[0, 0], [10, -4], [20, -4], [30, 0], [20, 4], [10, 4]]);
      for (var i = 0; i < 6; i++) {
        lm[leftEyeIds[i]] = eye[i];
        lm[rightEyeIds[i]] = eye[i];
      }
      expect(bothEyesAspectRatio(lm), closeTo(8 / 30, 1e-9));
    });
  });

  test('normalizeAngle: 178 -> -2 and -175 -> 5', () {
    expect(normalizeAngle(178), -2);
    expect(normalizeAngle(-175), 5);
  });

  group('face box', () {
    test('10% padding around the face', () {
      final b = faceBox(const [Offset(100, 100), Offset(200, 100), Offset(100, 250), Offset(200, 250)],
          640, 480);
      expect(b, const Rect.fromLTRB(90, 85, 210, 265));
    });
    test('stays inside the frame at the edge', () {
      final b = faceBox(const [Offset(0, 0), Offset(100, 100)], 640, 480);
      expect(b.topLeft, Offset.zero);
    });
  });

  group('company_settings.eye_closed_sec', () {
    test('3 s instead of 2 s: no alarm at 2.5 s, alarm at 3.1 s', () {
      final det = DrowsinessDetector(
          config: const GuardConfig().withCompanySettings(eyeClosedSec: 3.0))
        ..loadProfile(const DriverProfile(
            earThreshold: 0.225, baselineEar: 0.3, baselinePitch: 0, baselineRoll: 0));
      var (t, states) = run(det, 0, 2.5, ear: closedEar);
      expect(states.last, warning);
      (t, states) = run(det, t, 0.6, ear: closedEar);
      expect(states.last, drowsy);
    });
  });

  test('GuardLevel mapping for the screens', () {
    expect(DrowsinessState.alert.guardLevel, GuardLevel.safe);
    expect(DrowsinessState.critical.guardLevel, GuardLevel.critical);
    expect(DrowsinessState.calibrating.guardLevel, GuardLevel.calibrating);
  });
}
