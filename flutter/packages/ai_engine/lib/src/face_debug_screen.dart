// Debug screen (person 1, Phase 1): front camera + the 468 face points + FPS
// + how long each model takes. It is also the SPEED TEST: open it on the
// phone and read the numbers.
//
// Phase 1: this screen owns its own CameraController and runs the models on
// the main isolate. Phase 2 moves that into CameraFrameSource + guard_worker
// (isolate) and this screen reads CameraFrameSource.frames instead.
//
// Run on a phone (from the app folder):
//   flutter run -t packages/ai_engine/tool/face_debug_main.dart
import 'dart:collection';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';

import 'camera_frames.dart';
import 'face_landmarker.dart';
import 'phone_detector.dart';

class FaceDebugScreen extends StatefulWidget {
  const FaceDebugScreen({super.key});

  @override
  State<FaceDebugScreen> createState() => _FaceDebugScreenState();
}

/// Average of the last 30 values.
class _Avg {
  static const n = 30;
  final ListQueue<double> _v = ListQueue();
  void add(double x) {
    _v.add(x);
    if (_v.length > n) _v.removeFirst();
  }

  double get value => _v.isEmpty ? 0 : _v.reduce((a, b) => a + b) / _v.length;
  String get ms => value.toStringAsFixed(1);
}

class _FaceDebugScreenState extends State<FaceDebugScreen> {
  CameraController? _controller;
  CameraDescription? _camera;
  FaceLandmarker? _face;
  PhoneDetector? _phone;
  String? _error;

  ModelRunner _runner = ModelRunner.cpu;
  int _rotation = 0;
  bool _mirror = true;
  bool _flipOverlay = false;
  bool _phoneOn = true;
  bool _busy = false;
  bool _loading = true;

  // Results of the last frame.
  List<Offset>? _points;
  int _frameW = 0, _frameH = 0;
  double? _ear;

  // Speed.
  final _prepare = _Avg(), _detector = _Avg(), _landmark = _Avg(), _phoneMs = _Avg(), _total = _Avg();
  final ListQueue<int> _processedAt = ListQueue(), _arrivedAt = ListQueue();
  int _frameNo = 0, _detectorRuns = 0, _processed = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final cams = await availableCameras();
      _camera = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.front,
          orElse: () => cams.first);
      // Android front camera in portrait: turn by the sensor orientation (usually 270).
      _rotation = _camera!.sensorOrientation;
      _mirror = _camera!.lensDirection == CameraLensDirection.front;
      await _loadModels();
      final c = CameraController(
        _camera!,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isIOS ? ImageFormatGroup.bgra8888 : ImageFormatGroup.yuv420,
      );
      await c.initialize();
      await c.startImageStream(_onImage);
      if (!mounted) return;
      setState(() {
        _controller = c;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _loadModels() async {
    _face?.close();
    _phone?.close();
    _face = null;
    _phone = null;
    _face = await FaceLandmarker.create(runner: _runner);
    _phone = await PhoneDetector.create(runner: _runner);
  }

  void _onImage(CameraImage image) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _arrivedAt.add(now);
    while (_arrivedAt.first < now - 1000) {
      _arrivedAt.removeFirst();
    }
    final face = _face;
    if (_busy || face == null) return; // drop the frame: still busy
    _busy = true;
    try {
      final sw = Stopwatch()..start();
      final frame = CameraFrame.fromCameraImage(image, rotation: _rotation, mirror: _mirror);
      final result = face.process(frame);
      _prepare.add(face.lastPrepareMs);
      _landmark.add(face.lastLandmarkMs);
      if (face.lastRanDetector) {
        _detector.add(face.lastDetectorMs);
        _detectorRuns++;
      }
      // The phone model runs every 2nd frame (Step 7: PHONE_EVERY_N_FRAMES = 2).
      _frameNo++;
      if (_phoneOn && _phone != null && _frameNo.isEven) {
        _phone!.run(frame);
        _phoneMs.add(_phone!.lastModelMs + _phone!.lastPrepareMs);
      }
      _total.add(sw.elapsedMicroseconds / 1000);
      _processed++;
      _processedAt.add(now);
      while (_processedAt.first < now - 1000) {
        _processedAt.removeFirst();
      }
      final pts = result?.landmarks;
      setState(() {
        _points = pts;
        _frameW = frame.width;
        _frameH = frame.height;
        _ear = pts == null ? null : _tempEar(pts);
      });
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      _busy = false;
    }
  }

  // TEMPORARY EAR, only to check the eye points on this screen.
  // The real one is eyeAspectRatio() in measurements.dart (person 2).
  // DELETE in Phase 3 (TEAM_SPLIT.md).
  double _tempEar(List<Offset> p) {
    double one(List<int> i) =>
        ((p[i[1]] - p[i[5]]).distance + (p[i[2]] - p[i[4]]).distance) /
        (2 * (p[i[0]] - p[i[3]]).distance);
    return (one(const [362, 385, 387, 263, 373, 380]) + one(const [33, 160, 158, 133, 153, 144])) / 2;
  }

  Future<void> _setRunner(ModelRunner r) async {
    setState(() {
      _runner = r;
      _loading = true;
    });
    for (final a in [_prepare, _detector, _landmark, _phoneMs, _total]) {
      a._v.clear();
    }
    try {
      await _loadModels();
    } catch (e) {
      _error = 'GPU failed: $e';
      _runner = ModelRunner.cpu;
      await _loadModels();
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    final c = _controller;
    _controller = null;
    c?.stopImageStream().catchError((_) {}).whenComplete(c.dispose);
    _face?.close();
    _phone?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final fps = _processedAt.length;
    final camFps = _arrivedAt.length;
    final lines = <String>[
      if (_error != null) 'ERROR: $_error',
      'FPS $fps (camera $camFps)   ${_runner.name.toUpperCase()}   '
          '${_frameW}x$_frameH  rot $_rotation${_mirror ? ' mirror' : ''}',
      'face ${_points == null ? 'NOT found' : 'found'}   '
          'EAR (temp) ${_ear?.toStringAsFixed(3) ?? '-'}',
      'ms: total ${_total.ms} | prepare ${_prepare.ms} | landmark ${_landmark.ms} | '
          'detector ${_detector.ms} (${_detectorRuns}x) | phone ${_phoneOn ? _phoneMs.ms : 'off'}',
      'frames processed $_processed',
    ];

    return ColoredBox(
      color: const Color(0xFF000000),
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: c == null || !c.value.isInitialized
                    ? Text(_error ?? 'Starting camera...', style: _style)
                    : AspectRatio(
                        aspectRatio: _frameW > 0 ? _frameW / _frameH : 1 / c.value.aspectRatio,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CameraPreview(c),
                            CustomPaint(
                              painter: _PointsPainter(_points, _frameW, _frameH, _flipOverlay),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
            Container(
              width: double.infinity,
              color: const Color(0xCC000000),
              padding: const EdgeInsetsDirectional.all(8),
              child: Text(lines.join('\n'), style: _style),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.all(6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  _button(_runner == ModelRunner.cpu ? 'Use GPU' : 'Use CPU', _loading
                      ? null
                      : () => _setRunner(_runner == ModelRunner.cpu ? ModelRunner.gpu : ModelRunner.cpu)),
                  _button('Phone model ${_phoneOn ? 'ON' : 'OFF'}', () => setState(() => _phoneOn = !_phoneOn)),
                  _button('Rotate +90', () {
                    _face?.reset();
                    setState(() => _rotation = (_rotation + 90) % 360);
                  }),
                  _button('Mirror', () {
                    _face?.reset();
                    setState(() => _mirror = !_mirror);
                  }),
                  _button('Flip dots', () => setState(() => _flipOverlay = !_flipOverlay)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const _style = TextStyle(color: Color(0xFFFFFFFF), fontSize: 13, height: 1.3);

  Widget _button(String text, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: onTap == null ? const Color(0xFF444444) : const Color(0xFF1E6FD9),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(text, style: _style),
        ),
      );
}

class _PointsPainter extends CustomPainter {
  _PointsPainter(this.points, this.frameW, this.frameH, this.flip);
  final List<Offset>? points;
  final int frameW, frameH;
  final bool flip;

  static const _eyes = {362, 385, 387, 263, 373, 380, 33, 160, 158, 133, 153, 144};

  @override
  void paint(Canvas canvas, Size size) {
    final p = points;
    if (p == null || frameW == 0) return;
    final sx = size.width / frameW, sy = size.height / frameH;
    final dot = Paint()..color = const Color(0xFF00E676);
    final eye = Paint()..color = const Color(0xFFFF1744);
    final r = math.max(1.2, size.width / 300);
    for (var i = 0; i < p.length; i++) {
      final x = flip ? size.width - p[i].dx * sx : p[i].dx * sx;
      canvas.drawCircle(Offset(x, p[i].dy * sy), _eyes.contains(i) ? r * 1.8 : r,
          _eyes.contains(i) ? eye : dot);
    }
  }

  @override
  bool shouldRepaint(_PointsPainter old) => true;
}
