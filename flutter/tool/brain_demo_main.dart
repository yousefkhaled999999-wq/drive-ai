// Try GuardBrain on a phone with no camera: pick a FakeScenario and watch the
// state change, hear the real alarm (AlarmSound), feel the vibration, and see
// the events as ai_bridge.dart hands them to the app.
// Not part of the app. Run from the APP folder:
//   flutter run -t tool/brain_demo_main.dart
import 'dart:async';

import 'package:ai_engine/ai_engine.dart';
import 'package:drive_guard_ai/services/ai_bridge.dart';
import 'package:drive_guard_ai/services/alarm_sound.dart';
import 'package:flutter/material.dart';

/// What the fake calibration gives (EAR 0.30 open, head straight).
const _profile = DriverProfile(
    earThreshold: 0.225, baselineEar: 0.30, baselinePitch: 0.0, baselineRoll: 0.0);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(AlarmSound.load());
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true),
    home: const BrainDemoScreen(),
  ));
}

class BrainDemoScreen extends StatefulWidget {
  const BrainDemoScreen({super.key});

  @override
  State<BrainDemoScreen> createState() => _BrainDemoScreenState();
}

class _BrainDemoScreenState extends State<BrainDemoScreen> {
  FakeScenario? _scenario;
  FakeFrameSource? _source;
  GuardBrain? _brain;
  AiBridge? _bridge;
  StreamSubscription<FrameResult>? _frameSub;
  StreamSubscription<GuardState>? _stateSub;
  StreamSubscription<void>? _doneSub;

  GuardState? _state;
  FrameResult? _frame;
  final List<GuardEvent> _events = [];
  bool _finished = false;

  Future<void> _play(FakeScenario s) async {
    await _stop();
    final source = FakeFrameSource(s);
    final brain = GuardBrain(source);
    final bridge = AiBridge(
      brain,
      // The real alarm and vibration; events go to this screen, not a trip.
      recordEvent: (e) => setState(() => _events.add(e)),
      saveDraft: () async {},
    )..attach();
    _frameSub = source.frames.listen((f) => _frame = f);
    _stateSub = brain.states.listen((st) => setState(() => _state = st));
    setState(() {
      _scenario = s;
      _source = source;
      _brain = brain;
      _bridge = bridge;
      _events.clear();
      _state = null;
      _finished = false;
    });
    final calibrate = identical(s, FakeScenario.calibration);
    await brain.start(
        profile: _profile, mode: calibrate ? GuardMode.calibration : GuardMode.monitoring);
    _doneSub = source.done.asStream().listen((_) async {
      await bridge.detach(); // silence the alarm when the scenario ends
      if (mounted && identical(_source, source)) setState(() => _finished = true);
    });
  }

  Future<void> _stop() async {
    await _doneSub?.cancel();
    await _frameSub?.cancel();
    await _stateSub?.cancel();
    await _bridge?.detach();
    await _brain?.dispose();
    _doneSub = _frameSub = _stateSub = null;
    _bridge = null;
    _brain = null;
    _source = null;
  }

  @override
  void dispose() {
    unawaited(_stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final st = _state;
    return Scaffold(
      appBar: AppBar(title: const Text('GuardBrain demo (fake frames)')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in FakeScenario.all)
                  ChoiceChip(
                    label: Text('${s.name} (${s.seconds.toStringAsFixed(1)} s)'),
                    selected: identical(s, _scenario),
                    onSelected: (_) => _play(s),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (st == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Pick a scenario.', textAlign: TextAlign.center),
              )
            else ...[
              _StatusCard(state: st, finished: _finished),
              const SizedBox(height: 12),
              SizedBox(
                height: 220,
                child: CustomPaint(painter: _FacePainter(_frame, st)),
              ),
              const SizedBox(height: 12),
              _Numbers(state: st),
              const SizedBox(height: 12),
              Text('Events (${_events.length})',
                  style: Theme.of(context).textTheme.titleMedium),
              if (_events.isEmpty) const Text('none yet', style: TextStyle(color: Colors.white54)),
              for (final e in _events)
                Text('• ${e.type.apiName}  at ${e.startSec.toStringAsFixed(1)} s  '
                    'for ${e.durationSec.toStringAsFixed(1)} s'
                    '${e.direction == null ? '' : '  (${e.direction})'}'),
            ],
          ],
        ),
      ),
    );
  }
}

Color _levelColor(GuardLevel l) => switch (l) {
      GuardLevel.calibrating => Colors.blueGrey,
      GuardLevel.safe => Colors.green.shade700,
      GuardLevel.warning => Colors.amber.shade800,
      GuardLevel.drowsy => Colors.red.shade700,
      GuardLevel.critical => Colors.red.shade900,
      GuardLevel.phone => Colors.deepOrange.shade700,
    };

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.state, required this.finished});
  final GuardState state;
  final bool finished;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final calibrating = s.level == GuardLevel.calibrating;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _levelColor(s.level),
        borderRadius: BorderRadius.circular(12),
        border: s.shouldBeep ? Border.all(color: Colors.white, width: 4) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text(s.level.name.toUpperCase(),
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
            const Spacer(),
            if (s.shouldBeep) const Icon(Icons.volume_up, size: 32),
            Text('  t ${s.t.toStringAsFixed(1)} s'),
          ]),
          Text('reason: ${s.reason.name}'
              '${s.faceOutOfView ? '  (face out of view)' : ''}'),
          Text('calibration: ${s.calibrationStatus.name}'),
          if (calibrating) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: s.calibrationProgress),
            const SizedBox(height: 4),
            Text(s.inPosition ? 'in position' : s.positionHints.join(' · ')),
          ],
          if (finished)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Scenario finished.', style: TextStyle(fontStyle: FontStyle.italic)),
            ),
        ],
      ),
    );
  }
}

class _Numbers extends StatelessWidget {
  const _Numbers({required this.state});
  final GuardState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    String n(double? v, [int d = 2]) => v == null ? '-' : v.toStringAsFixed(d);
    final rows = [
      ('face', s.faceFound ? 'yes' : 'no'),
      ('EAR', n(s.ear, 3)),
      ('MAR', n(s.mar)),
      ('pitch / roll', '${n(s.pitch, 1)} / ${n(s.roll, 1)}'),
      ('eyes closed', '${n(s.eyeClosedSec, 1)} s'),
      ('head tilted', '${n(s.headTiltSec, 1)} s'),
      ('yawns (5 min)', '${s.yawnsLast5Min}'),
      ('PERCLOS', s.perclos == null ? '-' : '${(s.perclos! * 100).round()} %'),
      ('phone score', n(s.phoneScore)),
      ('phone', '${n(s.phoneSec, 1)} s'),
      ('alarm latency', s.lastAlarmLatencyMs == null ? '-' : '${s.lastAlarmLatencyMs!.round()} ms'),
    ];
    return Table(
      columnWidths: const {0: IntrinsicColumnWidth()},
      children: [
        for (final (k, v) in rows)
          TableRow(children: [
            Padding(
              padding: const EdgeInsets.only(right: 16, bottom: 2),
              child: Text(k, style: const TextStyle(color: Colors.white60)),
            ),
            Text(v, style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
          ]),
      ],
    );
  }
}

/// The fake face points (and the phone box), scaled into the box.
class _FacePainter extends CustomPainter {
  _FacePainter(this.frame, this.state);
  final FrameResult? frame;
  final GuardState state;

  @override
  void paint(Canvas canvas, Size size) {
    final f = frame;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black26);
    if (f == null) return;
    final scale = size.height / f.height;
    final dx = (size.width - f.width * scale) / 2;
    Offset map(Offset p) => Offset(dx + p.dx * scale, p.dy * scale);

    canvas.drawRect(
        Rect.fromLTWH(dx, 0, f.width * scale, f.height * scale),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.white24);
    final lm = f.landmarks;
    if (lm == null) {
      final tp = TextPainter(
          text: const TextSpan(text: 'no face', style: TextStyle(color: Colors.white54)),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(canvas, size.center(Offset(-tp.width / 2, -tp.height / 2)));
    } else {
      final dot = Paint()..color = _levelColor(state.level).withValues(alpha: 1);
      for (final p in lm) {
        canvas.drawCircle(map(p), 1.2, dot);
      }
      final eye = Paint()..color = Colors.cyanAccent;
      for (final i in [...leftEyeIds, ...rightEyeIds, ...mouthIds]) {
        canvas.drawCircle(map(lm[i]), 2.2, eye);
      }
    }
    final box = state.phoneBox;
    if (box != null) {
      canvas.drawRect(
          Rect.fromPoints(map(box.topLeft), map(box.bottomRight)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = Colors.orangeAccent);
    }
  }

  @override
  bool shouldRepaint(_FacePainter old) => true;
}
