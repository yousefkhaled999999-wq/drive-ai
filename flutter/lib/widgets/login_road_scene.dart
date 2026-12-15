import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/motion.dart';

/// 04 · Login background (matches the Figma frame): a dark road crossing the
/// top of the screen from bottom-left to top-right, one white car in the
/// middle of it inside a dashed scan ring, its blue headlight beam ahead and
/// a soft blue glow around it. The car (the only one) drives forward along
/// the road, bottom-left -> top-right, and loops; the lane lines scroll and
/// the ring slowly turns.
///
/// Laid out for the login's background box (top: 40, height: 510).
///
/// The road fades in over [fadeIn]. [chip] (the "Driver awake · Safe" chip)
/// rides along under the car, outside the fade, so it keeps its own entrance.
class LoginRoadScene extends StatefulWidget {
  const LoginRoadScene({super.key, this.chip, this.fadeIn = const Duration(milliseconds: 1000)});

  final Widget? chip;
  final Duration fadeIn;

  @override
  State<LoginRoadScene> createState() => _LoginRoadSceneState();
}

/// One loop: the car makes one pass along the road.
const _loop = Duration(seconds: 9);

/// How far below the car's centre the chip's top sits.
const _chipGap = 50.0;

/// The road path for a box of [size].
Path _roadPath(Size size) {
  final sx = size.width / 393;
  return Path()
    ..moveTo(-60 * sx, 236)
    ..quadraticBezierTo(206 * sx, 150, 460 * sx, -6);
}

/// Where the car is at loop time [v] (0..1): it drives forward along the road
/// (bottom-left -> top-right), entering and leaving a little past the road's
/// ends (with its ring) so it never pops in or out on screen.
({Offset pos, Offset dir}) _carPose(ui.PathMetric metric, double v) {
  final len = metric.length;
  const margin = 60.0;
  final carAt = -margin + v * (len + 2 * margin);
  final tan = metric.getTangentForOffset(carAt.clamp(0.0, len))!;
  final over = carAt < 0 ? carAt : (carAt > len ? carAt - len : 0.0);
  return (pos: tan.position + tan.vector * over, dir: tan.vector);
}

class _LoginRoadSceneState extends State<LoginRoadScene>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: _loop);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!Motion.reduced(context)) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final road = Entrance(
      type: EntranceType.fade,
      duration: widget.fadeIn,
      child: RepaintBoundary(
        child: CustomPaint(painter: _RoadPainter(_c), size: Size.infinite),
      ),
    );
    if (widget.chip == null) return road;
    return LayoutBuilder(
      builder: (context, box) {
        final metric = _roadPath(box.biggest).computeMetrics().first;
        return Stack(
          fit: StackFit.expand,
          children: [
            road,
            AnimatedBuilder(
              animation: _c,
              child: widget.chip,
              builder: (context, chip) {
                final pos = _carPose(metric, _c.value).pos;
                return Stack(
                  children: [
                    Positioned(
                      left: pos.dx,
                      top: pos.dy + _chipGap,
                      child: FractionalTranslation(
                        translation: const Offset(-0.5, 0),
                        child: chip,
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _RoadPainter extends CustomPainter {
  _RoadPainter(this.t) : super(repaint: t);

  final Animation<double> t;

  @override
  void paint(Canvas canvas, Size size) {
    final road = _roadPath(size);
    final metric = road.computeMetrics().first;
    final len = metric.length;

    final v = t.value;
    final car = _carPose(metric, v);
    final pos = car.pos;

    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // Soft glow around the car: eased falloff plus a blur so no rings show.
    canvas.drawCircle(
      pos,
      190,
      Paint()
        ..shader = ui.Gradient.radial(pos, 190, const [
          Color(0x2E00BFFF),
          Color(0x2200BFFF),
          Color(0x1200BFFF),
          Color(0x0600BFFF),
          Color(0x0000BFFF),
        ], const [0.0, 0.25, 0.5, 0.75, 1.0])
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24),
    );

    Paint stroke(Color c, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..color = c;

    // Asphalt with two light edge lines.
    canvas.drawPath(road, stroke(const Color(0x55FAFAFA), 70));
    canvas.drawPath(road, stroke(const Color(0xFF1A1A1A), 66));
    canvas.drawPath(road, stroke(const Color(0xFF141414), 58));

    // Dashed centre line (12 on / 14 off) scrolling backwards, 26 px/s
    // (234 px per 9 s loop = exactly 9 dash periods, so the loop is seamless).
    final lane = stroke(const Color(0x66FAFAFA), 2);
    final phase = (v * 234) % 26;
    for (var d = phase - 26; d < len; d += 26) {
      final a = d.clamp(0.0, len), b = (d + 12).clamp(0.0, len);
      if (b > a) canvas.drawPath(metric.extractPath(a, b), lane);
    }

    // Car, pointing along the road (its front is local -y).
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(math.atan2(car.dir.dy, car.dir.dx) + math.pi / 2);

    // Dashed scan ring (r 34), slowly turning.
    canvas.save();
    canvas.rotate(v * math.pi); // 30 dashes: a half turn loops seamlessly
    final ring = stroke(const Color(0xB3FAFAFA), 1.2);
    const n = 30;
    for (var i = 0; i < n; i++) {
      canvas.drawArc(Rect.fromCircle(center: Offset.zero, radius: 34),
          i * 2 * math.pi / n, (2 * math.pi / n) * 0.5, false, ring);
    }
    canvas.restore();

    canvas.scale(0.5);
    _drawCar(canvas);
    canvas.restore();

    canvas.restore();
  }

  /// A top-down car, front at local -y, in a 40 x 80 box around the origin.
  static void _drawCar(Canvas canvas) {
    // Headlight beam ahead of the car.
    canvas.drawPath(
      Path()
        ..moveTo(-14, -40)
        ..lineTo(-30, -120)
        ..lineTo(30, -120)
        ..lineTo(14, -40)
        ..close(),
      Paint()
        ..shader = ui.Gradient.linear(const Offset(0, -40), const Offset(0, -125), const [
          Color(0x5500BFFF),
          Color(0x0000BFFF),
        ])
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    void r(double x, double y, double w, double h, double rad, Color c) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(rad)),
          Paint()..color = c,
        );
    r(-24, -17, 5, 8, 2, const Color(0xCCFAFAFA)); // mirrors
    r(19, -17, 5, 8, 2, const Color(0xCCFAFAFA));
    r(-20, -40, 40, 80, 13, const Color(0xFFFAFAFA)); // body
    r(-15, -22, 30, 14, 4, const Color(0xFF0A0A0A)); // windscreen
    r(-14, 18, 28, 9, 3, const Color(0xFF0A0A0A)); // rear window
    r(-16, -40, 7, 3, 1.5, const Color(0xFF00BFFF)); // headlights
    r(9, -40, 7, 3, 1.5, const Color(0xFF00BFFF));
    r(-16, 37, 7, 3, 1.5, const Color(0xFFE53935)); // tail lights
    r(9, 37, 7, 3, 1.5, const Color(0xFFE53935));
  }

  @override
  bool shouldRepaint(_RoadPainter old) => false;
}
