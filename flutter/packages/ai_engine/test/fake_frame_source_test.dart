// The fake face must read back exactly what the scenario asked for, through
// the same code as the camera path.
import 'package:ai_engine/ai_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('fakeLandmarks', () {
    for (final (ear, mar) in [(0.30, 0.05), (0.10, 0.75), (0.22, 0.4)]) {
      test('EAR $ear and MAR $mar read back', () {
        final lm = fakeLandmarks(ear: ear, mar: mar, pitch: 12, roll: -9);
        expect(lm, hasLength(FrameResult.landmarkCount));
        expect(bothEyesAspectRatio(lm), closeTo(ear, 1e-9));
        expect(mouthAspectRatioOf(lm), closeTo(mar, 1e-9));
      });
    }

    for (final (pitch, yaw, roll) in [
      (0.0, 0.0, 0.0),
      (30.0, 0.0, 0.0),
      (-25.0, 0.0, 0.0),
      (0.0, 0.0, 30.0),
      (0.0, 0.0, -30.0),
      (18.0, 8.0, -5.0),
    ]) {
      test('head pose ($pitch, $yaw, $roll) reads back', () {
        final lm = fakeLandmarks(pitch: pitch, yaw: yaw, roll: roll);
        final pose = headPoseOf(lm, 480, 720)!;
        expect(pose.pitch, closeTo(pitch, 0.01));
        expect(pose.yaw, closeTo(yaw, 0.01));
        expect(pose.roll, closeTo(roll, 0.01));
      });
    }

    test('a straight face is in the calibration oval', () {
      final lm = fakeLandmarks();
      final pose = headPoseOf(lm, 480, 720)!;
      final hints = checkPosition(
          faceBox(lm, 480, 720, pad: 0), 480, 720, pose.pitch, pose.yaw, pose.roll);
      expect(hints, isEmpty);
    });

    test('a far face asks to move closer', () {
      final lm = fakeLandmarks(distance: 2.0);
      final pose = headPoseOf(lm, 480, 720)!;
      final hints = checkPosition(
          faceBox(lm, 480, 720, pad: 0), 480, 720, pose.pitch, pose.yaw, pose.roll);
      expect(hints, contains('Move closer to the camera'));
    });
  });

  group('FakeScenario.frames', () {
    test('time, face and phone follow the segments', () {
      final frames = FakeScenario.phone.frames().toList();
      expect(frames, hasLength(300)); // 10 s at 30 fps
      expect(frames.first.t, 0.0);
      expect(frames[30].t, closeTo(1.0, 1e-12));
      expect(frames.every((f) => f.hasFace), isTrue);
      // The phone model runs on every 2nd frame only.
      expect(frames[0].phoneScore, 0.0);
      expect(frames[1].phoneScore, isNull);
      expect(frames[100].phoneScore, 0.9); // 3.33 s: phone in hand
      expect(frames[100].phoneBox, isNotNull);
    });

    test('no face gives null landmarks', () {
      final frames = FakeScenario.faceOut.frames().toList();
      expect(frames[90].hasFace, isFalse); // 3.0 s
      expect(frames[89].hasFace, isTrue);
    });

    test('every scenario is at least 5 s', () {
      expect(FakeScenario.all.length, greaterThanOrEqualTo(5));
      for (final s in FakeScenario.all) {
        expect(s.seconds, greaterThanOrEqualTo(5.0), reason: s.name);
      }
    });
  });

  group('FakeFrameSource', () {
    test('fast mode emits every frame, then done completes', () async {
      final source = FakeFrameSource(FakeScenario.phone, realtime: false);
      final got = <FrameResult>[];
      source.frames.listen(got.add);
      await source.start();
      await source.done;
      expect(got, hasLength(300));
      expect(source.controller, isNull);
      expect(source.isRunning, isFalse);
    });

    test('stop() ends it early and is safe twice', () async {
      final source = FakeFrameSource(FakeScenario.phone, realtime: false);
      final got = <FrameResult>[];
      source.frames.listen((f) {
        got.add(f);
        if (got.length == 45) source.stop();
      });
      await source.start();
      await source.done;
      await source.stop();
      expect(got.length, lessThan(300));
    });

    test('loop keeps the clock going forward', () async {
      final source = FakeFrameSource(
          const FakeScenario('short', [FakeSegment.normal(1.0)]),
          realtime: false,
          loop: true);
      final got = <FrameResult>[];
      source.frames.listen((f) {
        got.add(f);
        if (got.length == 75) source.stop();
      });
      await source.start();
      await source.done;
      expect(got[30].t, closeTo(1.0, 1e-12));
      for (var i = 1; i < got.length; i++) {
        expect(got[i].t, greaterThan(got[i - 1].t));
      }
    });

    test('realtime mode emits on a timer', () async {
      final source = FakeFrameSource(
          const FakeScenario('short', [FakeSegment.normal(0.2)]));
      final got = <FrameResult>[];
      source.frames.listen(got.add);
      await source.start();
      await source.done;
      expect(got, hasLength(6));
    });
  });
}
