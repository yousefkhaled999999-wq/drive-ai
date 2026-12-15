// Drive Guard motion tokens and reusable animations.
// Values come from "DriveGuard-Animation-Spec.md" (sections 1 and 6).
// Every screen uses these instead of its own durations and curves.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

class Motion {
  // Easing
  static const Curve easeOutSoft = Cubic(0.2, 0.8, 0.2, 1);
  static const Curve easeInOut = Curves.easeInOut;
  static const Curve easeOut = Curves.easeOut;
  static const Curve linear = Curves.linear;
  static const Curve gaugeEase = Cubic(0.3, 0.7, 0.2, 1);
  static const Curve springBack = Cubic(0.3, 1.6, 0.5, 1);
  static const Curve splashExit = Cubic(0.6, 0, 0.4, 1);
  static const Curve driveOff = Cubic(0.5, 0, 0.8, 0.4);

  // Durations
  static const Duration rise = Duration(milliseconds: 500);
  static const Duration fade = Duration(milliseconds: 400);
  static const Duration pop = Duration(milliseconds: 550);
  static const Duration slide = Duration(milliseconds: 550);
  static const Duration breathe = Duration(milliseconds: 2400);
  static const Duration ripple = Duration(milliseconds: 2400);
  static const Duration liveDot = Duration(milliseconds: 1300);
  static const Duration growX = Duration(milliseconds: 900);
  static const Duration press = Duration(milliseconds: 150);
  static const Duration sheetUp = Duration(milliseconds: 550);
  static const Duration screenDissolve = Duration(milliseconds: 250);
  static const Duration reducedFade = Duration(milliseconds: 180);

  // Distances
  static const double riseOffset = 18;
  static const double slideOffset = 60;

  // Staggering between siblings
  static const int staggerMs = 70;

  /// True when the OS "Reduce Motion" / "Remove animations" setting is on.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeOf(context)?.disableAnimations ?? false;
}

/// Milliseconds as a Duration, to keep the spec's delays readable.
Duration ms(int value) => Duration(milliseconds: value);

/// Screen-to-screen dissolve (the default in the Figma prototype).
Route<T> fadeRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    transitionDuration: Motion.screenDissolve,
    reverseTransitionDuration: Motion.screenDissolve,
    pageBuilder: (_, __, ___) => page,
    transitionsBuilder: (_, animation, __, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

/// Forward slide from the right (back = from the left), used by the
/// onboarding carousel and pushed sub-screens.
Route<T> slideRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    transitionDuration: Motion.slide,
    reverseTransitionDuration: Motion.screenDissolve,
    pageBuilder: (_, __, ___) => page,
    transitionsBuilder: (context, animation, __, child) {
      if (Motion.reduced(context)) {
        return FadeTransition(opacity: animation, child: child);
      }
      final curved = CurvedAnimation(parent: animation, curve: Motion.easeOutSoft);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(begin: const Offset(0.15, 0), end: Offset.zero)
              .animate(curved),
          child: child,
        ),
      );
    },
  );
}

enum EntranceType { rise, fade, pop, slideInRight, slideInLeft, zoomIn }

/// Plays an entrance once when the widget mounts.
/// rise: opacity 0 + translateY 18 -> visible.
/// pop: scale 0.4 -> 1.08 (60%) -> 1 with fade.
/// With Reduce Motion every type becomes a short fade.
class Entrance extends StatefulWidget {
  const Entrance({
    super.key,
    required this.child,
    this.type = EntranceType.rise,
    this.delay = Duration.zero,
    this.duration,
    this.curve = Motion.easeOutSoft,
  });

  final Widget child;
  final EntranceType type;
  final Duration delay;
  final Duration? duration;
  final Curve curve;

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  Timer? _timer;
  bool _reduced = false;
  bool _started = false;

  Duration get _delay => widget.delay;

  Duration get _duration {
    if (widget.duration != null) return widget.duration!;
    switch (widget.type) {
      case EntranceType.pop:
        return Motion.pop;
      case EntranceType.fade:
        return Motion.fade;
      case EntranceType.slideInLeft:
      case EntranceType.slideInRight:
        return Motion.slide;
      case EntranceType.zoomIn:
        return const Duration(milliseconds: 500);
      case EntranceType.rise:
        return Motion.rise;
    }
  }

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: _duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _reduced = Motion.reduced(context);
    if (_reduced) {
      _c.duration = Motion.reducedFade;
    }
    if (_delay == Duration.zero || _reduced) {
      _c.forward();
    } else {
      _timer = Timer(_delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final raw = _c.value;
        if (_reduced || widget.type == EntranceType.fade) {
          return Opacity(opacity: raw, child: child);
        }
        final t = widget.curve.transform(raw);
        switch (widget.type) {
          case EntranceType.rise:
            return Opacity(
              opacity: t.clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(0, Motion.riseOffset * (1 - t)),
                child: child,
              ),
            );
          case EntranceType.pop:
            // 0.4 -> 1.08 at 60% -> 1.0
            final double scale = raw < 0.6
                ? 0.4 + (1.08 - 0.4) * Motion.easeOutSoft.transform(raw / 0.6)
                : 1.08 - 0.08 * Curves.easeOut.transform((raw - 0.6) / 0.4);
            return Opacity(
              opacity: (raw / 0.6).clamp(0.0, 1.0),
              child: Transform.scale(scale: scale, child: child),
            );
          case EntranceType.slideInRight:
          case EntranceType.slideInLeft:
            final dir = widget.type == EntranceType.slideInRight ? 1 : -1;
            return Opacity(
              opacity: t.clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(dir * Motion.slideOffset * (1 - t), 0),
                child: child,
              ),
            );
          case EntranceType.zoomIn:
            return Opacity(
              opacity: t.clamp(0.0, 1.0),
              child: Transform.scale(scale: 0.92 + 0.08 * t, child: child),
            );
          case EntranceType.fade:
            return Opacity(opacity: raw, child: child);
        }
      },
    );
  }
}

/// A repeating animation that runs only while visible and is turned off
/// by Reduce Motion (the builder then always gets t = 0).
class Loop extends StatefulWidget {
  const Loop({
    super.key,
    required this.duration,
    required this.builder,
    this.delay = Duration.zero,
    this.reverse = false,
    this.keepWhenReduced = false,
    this.child,
  });

  final Duration duration;
  final Duration delay;
  final bool reverse;

  /// Meaningful loops (like the alert background) keep running with
  /// Reduce Motion, at half speed.
  final bool keepWhenReduced;
  final Widget? child;
  final Widget Function(BuildContext context, double t, Widget? child) builder;

  @override
  State<Loop> createState() => _LoopState();
}

class _LoopState extends State<Loop> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  Timer? _timer;
  bool _off = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduced = Motion.reduced(context);
    if (reduced && !widget.keepWhenReduced) {
      _off = true;
      return;
    }
    if (reduced) _c.duration = widget.duration * 1.7;
    void start() => _c.repeat(reverse: widget.reverse);
    if (widget.delay == Duration.zero) {
      start();
    } else {
      _timer = Timer(widget.delay, () {
        if (mounted) start();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_off) return widget.builder(context, 0, widget.child);
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) => widget.builder(context, _c.value, child),
    );
  }
}

/// breathe: scale 1 -> 1.06 -> 1, 2400 ms loop.
class Breathe extends StatelessWidget {
  const Breathe({
    super.key,
    required this.child,
    this.amount = 0.06,
    this.delay = Duration.zero,
    this.duration = Motion.breathe,
  });

  final Widget child;
  final double amount;
  final Duration delay;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return Loop(
      duration: duration,
      delay: delay,
      child: child,
      builder: (context, t, child) {
        final s = 1 + amount * math.sin(t * math.pi);
        return Transform.scale(scale: s, child: child);
      },
    );
  }
}

/// ripple: a ring that grows from scale 1 to [maxScale] while fading out.
class RippleRing extends StatelessWidget {
  const RippleRing({
    super.key,
    required this.size,
    required this.color,
    this.delay = Duration.zero,
    this.duration = Motion.ripple,
    this.maxScale = 1.7,
    this.startOpacity = 0.35,
    this.filled = false,
    this.strokeWidth = 2,
  });

  final double size;
  final Color color;
  final Duration delay;
  final Duration duration;
  final double maxScale;
  final double startOpacity;
  final bool filled;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final ring = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? color : null,
        border: filled ? null : Border.all(color: color, width: strokeWidth),
      ),
    );
    return IgnorePointer(
      child: Loop(
        duration: duration,
        delay: delay,
        child: ring,
        builder: (context, t, child) {
          if (t == 0) return Opacity(opacity: 0, child: child);
          final e = Motion.easeOut.transform(t);
          return Opacity(
            opacity: (startOpacity * (1 - e)).clamp(0.0, 1.0),
            child: Transform.scale(scale: 1 + (maxScale - 1) * e, child: child),
          );
        },
      ),
    );
  }
}

/// livedot: a small dot with a ring expanding 0 -> 7 px, alpha 0.7 -> 0.
class LiveDot extends StatelessWidget {
  const LiveDot({super.key, this.color = const Color(0xFF66BB6A), this.size = 7});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
    return SizedBox(
      width: size,
      height: size,
      child: Loop(
        duration: Motion.liveDot,
        child: dot,
        builder: (context, t, child) {
          return Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: t == 0
                  ? null
                  : [
                      BoxShadow(
                        color: color.withValues(alpha: 0.7 * (1 - t)),
                        spreadRadius: 7 * t,
                      ),
                    ],
            ),
            child: child,
          );
        },
      ),
    );
  }
}

/// float: translateY 0 -> -[distance] -> 0 on its own loop.
class FloatY extends StatelessWidget {
  const FloatY({
    super.key,
    required this.child,
    this.distance = 5,
    this.duration = const Duration(milliseconds: 3200),
    this.delay = Duration.zero,
  });

  final Widget child;
  final double distance;
  final Duration duration;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    return Loop(
      duration: duration,
      delay: delay,
      child: child,
      builder: (context, t, child) => Transform.translate(
        offset: Offset(0, -distance * math.sin(t * math.pi)),
        child: child,
      ),
    );
  }
}

/// press: scales the child to [pressedScale] while a finger is down.
/// It uses a Listener, so the child's own onTap keeps working.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.pressedScale = 0.97});

  /// List rows use 0.98.
  const PressScale.row({super.key, required this.child}) : pressedScale = 0.98;

  final Widget child;
  final double pressedScale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.pressedScale : 1,
        duration: Motion.press,
        curve: Motion.easeOutSoft,
        child: widget.child,
      ),
    );
  }
}

/// growX: scaleX 0 -> 1 anchored at the left edge.
class GrowX extends StatelessWidget {
  const GrowX({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = Motion.growX,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return _DelayedTween(
      delay: delay,
      duration: duration,
      curve: Motion.easeOutSoft,
      child: child,
      builder: (context, t, child) => Transform(
        alignment: AlignmentDirectional.centerStart, // grows from the reading start
        transform: Matrix4.diagonal3Values(t, 1, 1),
        child: child,
      ),
    );
  }
}

/// Animates a number from 0 to [value] (gauges and counters).
/// With Reduce Motion the final value shows at once.
class CountUp extends StatelessWidget {
  const CountUp({
    super.key,
    required this.value,
    required this.builder,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 900),
    this.curve = Curves.easeOutCubic,
  });

  final double value;
  final Duration delay;
  final Duration duration;
  final Curve curve;
  final Widget Function(BuildContext context, double current) builder;

  @override
  Widget build(BuildContext context) {
    return _DelayedTween(
      delay: delay,
      duration: duration,
      curve: curve,
      builder: (context, t, _) => builder(context, value * t),
    );
  }
}

class _DelayedTween extends StatefulWidget {
  const _DelayedTween({
    required this.delay,
    required this.duration,
    required this.curve,
    required this.builder,
    this.child,
  });

  final Duration delay;
  final Duration duration;
  final Curve curve;
  final Widget? child;
  final Widget Function(BuildContext, double, Widget?) builder;

  @override
  State<_DelayedTween> createState() => _DelayedTweenState();
}

class _DelayedTweenState extends State<_DelayedTween>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  Timer? _timer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.reduced(context)) {
      _c.value = 1;
      return;
    }
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _timer = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) =>
          widget.builder(context, widget.curve.transform(_c.value), child),
    );
  }
}

/// Spinner -> success check, used by every submit button.
class SubmitButtonContent extends StatelessWidget {
  const SubmitButtonContent({
    super.key,
    required this.state,
    required this.label,
    required this.color,
  });

  final SubmitState state;
  final Widget label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    Widget child;
    switch (state) {
      case SubmitState.idle:
        child = KeyedSubtree(key: const ValueKey('idle'), child: label);
        break;
      case SubmitState.loading:
        // 22 px, 2.5 px stroke, one turn every 700 ms (linear).
        child = Loop(
          key: const ValueKey('loading'),
          duration: const Duration(milliseconds: 700),
          keepWhenReduced: true,
          builder: (context, t, _) => Transform.rotate(
            angle: t * 2 * math.pi,
            child: CustomPaint(
              size: const Size(22, 22),
              painter: _SpinnerPainter(color),
            ),
          ),
        );
        break;
      case SubmitState.success:
        // The check pops (400 ms) while its path draws (400 ms, from 100 ms).
        child = Entrance(
          key: const ValueKey('success'),
          type: EntranceType.pop,
          duration: const Duration(milliseconds: 400),
          child: DrawnCheck(color: color, size: 24, delay: const Duration(milliseconds: 100)),
        );
        break;
    }
    return AnimatedSwitcher(duration: const Duration(milliseconds: 200), child: child);
  }
}

enum SubmitState { idle, loading, success }

/// How long the submit spinner shows at least (about 1100 ms), so a fast
/// server answer doesn't make it flash.
const Duration submitSpinMin = Duration(milliseconds: 1100);

/// Waits for [work], and for at least [submitSpinMin].
Future<T> withMinSpin<T>(Future<T> work) async {
  final results = await Future.wait<Object?>([work, Future<void>.delayed(submitSpinMin)]);
  return results.first as T;
}

/// A faint full ring with a bright quarter on top (the spinner).
class _SpinnerPainter extends CustomPainter {
  _SpinnerPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const w = 2.5;
    final rect = (Offset.zero & size).deflate(w / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, 2 * math.pi, false, p..color = color.withValues(alpha: 0.25));
    canvas.drawArc(rect, -math.pi / 2, math.pi / 2, false, p..color = color);
  }

  @override
  bool shouldRepaint(_SpinnerPainter old) => old.color != color;
}

/// A check mark whose path draws itself (400 ms by default).
class DrawnCheck extends StatelessWidget {
  const DrawnCheck({
    super.key,
    required this.color,
    this.size = 24,
    this.strokeWidth = 2.5,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 400),
  });

  final Color color;
  final double size;
  final double strokeWidth;
  final Duration delay;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return _DelayedTween(
      delay: delay,
      duration: duration,
      curve: Motion.easeOutSoft,
      builder: (context, t, _) => CustomPaint(
        size: Size.square(size),
        painter: _CheckPainter(color, strokeWidth, t),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.color, this.width, this.t);
  final Color color;
  final double width;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    final s = size.width / 24;
    final path = Path()
      ..moveTo(5 * s, 12.5 * s)
      ..lineTo(10 * s, 17.5 * s)
      ..lineTo(19 * s, 7 * s);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * t),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.t != t || old.color != color;
}
