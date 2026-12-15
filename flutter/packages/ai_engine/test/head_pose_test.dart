// Head pose: the test_head_pose_math checks from test_step6.py, plus a
// comparison with OpenCV on 300 faces (test/golden/head_pose_golden.json,
// made by tool/export_golden.py). Allowed difference: 0.5 degrees.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:ai_engine/ai_engine.dart';
import 'package:ai_engine/src/head_pose.dart' show rodrigues, rotationToEuler;
import 'package:flutter_test/flutter_test.dart';

/// Same as project_face() in test_step6.py: the 3D face turned down by
/// [pitchDownDeg], 600 mm in front of a 640x480 camera.
List<Offset> projectFace(double pitchDownDeg, {int w = 640, int h = 480}) {
  final a = pitchDownDeg * math.pi / 180;
  return [
    for (final m in modelPoints3d)
      () {
        final x = m[0];
        final y = math.cos(a) * m[1] - math.sin(a) * m[2];
        final z = math.sin(a) * m[1] + math.cos(a) * m[2] + 600.0;
        return Offset(w * x / z + w / 2, w * y / z + h / 2);
      }()
  ];
}

void main() {
  group('head pose math (test_step6.py)', () {
    test('straight head -> pitch near 0, not +-180', () {
      final p = estimateHeadPose(projectFace(0), 640, 480)!;
      expect(p.pitch.abs(), lessThan(3));
    });
    test('head down 25 deg -> positive pitch (HEAD_DOWN_SIGN = +1)', () {
      final p = estimateHeadPose(projectFace(25), 640, 480)!;
      expect(p.pitch * const GuardConfig().headDownSign, greaterThan(20));
    });
    test('head up 25 deg -> negative pitch (head back)', () {
      final p = estimateHeadPose(projectFace(-25), 640, 480)!;
      expect(p.pitch * const GuardConfig().headDownSign, lessThan(-20));
    });
    test('exact points give the exact angle back', () {
      final p = estimateHeadPose(projectFace(12), 640, 480)!;
      expect(p.pitch, closeTo(12, 1e-3));
      expect(p.yaw, closeTo(0, 1e-3));
      expect(p.roll, closeTo(0, 1e-3));
    });
  });

  test('rotationToEuler(rodrigues(r)) gives back x/y/z rotations', () {
    const rad = math.pi / 180;
    expect(rotationToEuler(rodrigues([20 * rad, 0, 0]))[0], closeTo(20, 1e-9));
    expect(rotationToEuler(rodrigues([0, -15 * rad, 0]))[1], closeTo(-15, 1e-9));
    expect(rotationToEuler(rodrigues([0, 0, 30 * rad]))[2], closeTo(30, 1e-9));
  });

  group('same angles as OpenCV (golden)', () {
    final cases = jsonDecode(File('test/golden/head_pose_golden.json').readAsStringSync()) as List;
    var worst = 0.0;

    for (var i = 0; i < cases.length; i++) {
      final c = cases[i] as Map<String, dynamic>;
      test('face $i', () {
        final pts = [
          for (final p in c['points'] as List)
            Offset((p[0] as num).toDouble(), (p[1] as num).toDouble())
        ];
        final pose = estimateHeadPose(pts, c['w'] as int, c['h'] as int);
        expect(pose, isNotNull);
        final diffs = [
          (pose!.pitch - (c['pitch'] as num)).abs(),
          (pose.yaw - (c['yaw'] as num)).abs(),
          (pose.roll - (c['roll'] as num)).abs(),
        ];
        final d = diffs.reduce(math.max);
        worst = math.max(worst, d);
        expect(d, lessThan(0.5),
            reason: 'Dart $pose vs OpenCV (${c['pitch']}, ${c['yaw']}, ${c['roll']})');
      });
    }

    tearDownAll(() {
      // ignore: avoid_print
      print('head pose: biggest difference from OpenCV = ${worst.toStringAsFixed(6)} deg '
          'over ${cases.length} faces');
    });
  });
}
