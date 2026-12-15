// Try the engine by hand: prints what the detector decides, second by second.
// Run:  cd packages/ai_engine && flutter test tool/demo_test.dart
// Change the scenario below (seconds, ear, pitch, roll, mar, phone) and run again.
// ignore_for_file: avoid_print
import 'package:ai_engine/ai_engine.dart';
import 'package:flutter_test/flutter_test.dart';

/// One part of the drive. ear < 0.225 = eyes closed (after calibration on 0.30).
class Part {
  const Part(this.label, this.seconds,
      {this.ear = 0.30, this.pitch = 0, this.roll = 0, this.mar = 0.05, this.phone = 0.0,
      this.face = true});
  final String label;
  final double seconds, ear, mar, phone;
  final double? pitch, roll;
  final bool face;
}

const scenario = [
  Part('calibration: look at the camera', 5.2),
  Part('driving normally', 3),
  Part('eyes closed', 4, ear: 0.10),
  Part('eyes open again', 2),
  Part('head down', 5, pitch: 30),
  Part('head up', 2),
  Part('yawn', 2, mar: 0.8),
  Part('normal', 4),
  Part('phone in hand', 5, phone: 0.9),
  Part('phone down', 2),
  Part('face out of camera', 6, face: false),
  Part('face back', 2),
];

void main() {
  test('demo', () {
    const fps = 30;
    final det = DrowsinessDetector();
    final phone = PhoneLogic();
    var t = 0.0;
    var lastLine = '';
    for (final part in scenario) {
      print('\n--- ${part.label} (${part.seconds} s) ---');
      for (var i = 0; i < (part.seconds * fps).round(); i++) {
        final state = part.face
            ? det.update(part.ear, part.mar, part.pitch, t, roll: part.roll)
            : det.faceLost(t);
        if (det.calibrated) phone.update(part.phone, t);
        // A new line only when the state, the alarm or the phone state changes.
        final line = '${state.pythonName.padRight(11)} '
            'beep=${det.shouldBeep || phone.shouldBeep ? 'YES' : 'no '}  '
            'phone=${phone.state.pythonName.padRight(7)}';
        if (line != lastLine) {
          print('t=${t.toStringAsFixed(2).padLeft(6)}s  $line  ${det.reason}');
          lastLine = line;
        }
        t += 1 / fps;
      }
    }
    print('\nEvents (what goes to the trip summary / server):');
    for (final e in [...det.events, ...phone.events]..sort((a, b) => a.startSec.compareTo(b.startSec))) {
      print('  ${e.type.apiName.padRight(12)} start ${e.startSec}s  '
          'duration ${e.durationSec}s${e.direction == null ? '' : '  (${e.direction})'}');
    }
    final latencies = [...det.alarmLatencies, ...phone.alarmLatencies];
    print('Alarm latency: max ${(latencies.reduce((a, b) => a > b ? a : b) * 1000).round()} ms '
        '(target < 2000 ms)');
  });
}
