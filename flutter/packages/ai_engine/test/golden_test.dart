// Dart must give EXACTLY what the Python code gives: the same state and
// reason on every frame, the same events, the same alarms.
// The expected values come from the real Python code:
//   python tool/export_golden.py --python-dir <folder with step6/step7>
import 'dart:convert';
import 'dart:io';

import 'package:ai_engine/ai_engine.dart';
import 'package:flutter_test/flutter_test.dart';

const tol = 1e-8; // Python rounded the numbers to 9 decimals

double _d(Object? v) => (v as num).toDouble();
double? _dn(Object? v) => v == null ? null : (v as num).toDouble();

void main() {
  group('drowsiness = Python', () {
    final scenarios =
        jsonDecode(File('test/golden/drowsiness_golden.json').readAsStringSync()) as List;

    for (final s in scenarios.cast<Map<String, dynamic>>()) {
      test(s['name'], () {
        final det = DrowsinessDetector();
        final profile = s['profile'];
        if (profile != null) det.loadProfile(DriverProfile.fromJson(profile)!);
        final frames = s['frames'] as List;
        final expected = s['expected'] as List;

        for (var i = 0; i < frames.length; i++) {
          final f = frames[i] as List;
          if (f.length == 1 && f[0] == 'recalibrate') {
            det.recalibrate();
            continue;
          }
          final t = _d(f[0]);
          final state = f.length == 1
              ? det.faceLost(t)
              : det.update(_d(f[1]), _d(f[2]), _dn(f[3]), t,
                  roll: _dn(f[4]), inPosition: f[5] == 1);

          final e = expected[i] as List;
          final where = 'frame $i (t=$t)';
          expect(state.pythonName, e[0], reason: '$where state');
          expect(det.reason, e[1], reason: '$where reason');
          expect(det.eyeTimer.duration(t), closeTo(_d(e[2]), tol), reason: '$where eye_sec');
          expect(det.headTimer.duration(t), closeTo(_d(e[3]), tol), reason: '$where head_sec');
          expect(det.perclos, closeTo(_d(e[4]), tol), reason: '$where perclos');
          expect(det.yawnTimes.length, e[5], reason: '$where yawns');
          expect(det.calibrator.progress(), closeTo(_d(e[6]), tol), reason: '$where progress');
          expect(det.events.length, e[7], reason: '$where events');
          expect(det.alarmLatencies.length, e[8], reason: '$where alarms');
        }

        final events = s['events'] as List;
        expect(det.events, hasLength(events.length));
        for (var i = 0; i < events.length; i++) {
          final e = events[i] as Map<String, dynamic>;
          final got = det.events[i];
          expect(got.type.apiName, e['type']);
          expect(got.startSec, _d(e['start_time']), reason: 'event $i start');
          expect(got.durationSec, _d(e['duration_sec']), reason: 'event $i duration');
          expect(got.direction, e['direction'], reason: 'event $i direction');
        }

        final lat = s['alarm_latencies'] as List;
        expect(det.alarmLatencies, hasLength(lat.length));
        for (var i = 0; i < lat.length; i++) {
          expect(det.alarmLatencies[i], closeTo(_d(lat[i]), tol));
        }
        expect(det.earThreshold, closeTo(_d(s['ear_threshold']), 1e-12));

        final pyProfile = s['profile_out'] as Map?;
        expect(det.profile()?.toJson(), pyProfile, reason: 'saved profile');
      });
    }
  });

  group('phone = Python', () {
    final data = jsonDecode(File('test/golden/phone_golden.json').readAsStringSync())
        as Map<String, dynamic>;
    final config = GuardConfig(phoneThreshold: _d(data['threshold']));
    test('Python used the default threshold', () {
      expect(_d(data['threshold']), const GuardConfig().phoneThreshold);
    });

    for (final s in (data['scenarios'] as List).cast<Map<String, dynamic>>()) {
      test(s['name'], () {
        final d = PhoneLogic(config: config);
        final frames = s['frames'] as List;
        final expected = s['expected'] as List;
        for (var i = 0; i < frames.length; i++) {
          final f = frames[i] as List;
          final t = _d(f[0]);
          final state = d.update(_d(f[1]), t);
          final e = expected[i] as List;
          final where = 'frame $i (t=$t)';
          expect(state.pythonName, e[0], reason: '$where state');
          expect(d.avgProb, closeTo(_d(e[1]), tol), reason: '$where avg_prob');
          expect(d.seconds(t), closeTo(_d(e[2]), tol), reason: '$where seconds');
          expect(d.events.length, e[3], reason: '$where events');
        }
        final events = s['events'] as List;
        expect(d.events, hasLength(events.length));
        for (var i = 0; i < events.length; i++) {
          final e = events[i] as Map<String, dynamic>;
          expect(d.events[i].type.apiName, e['type']);
          expect(d.events[i].startSec, _d(e['start_time']));
          expect(d.events[i].durationSec, _d(e['duration_sec']));
        }
        final lat = s['alarm_latencies'] as List;
        expect(d.alarmLatencies, hasLength(lat.length));
        for (var i = 0; i < lat.length; i++) {
          expect(d.alarmLatencies[i], closeTo(_d(lat[i]), tol));
        }
      });
    }
  });
}
