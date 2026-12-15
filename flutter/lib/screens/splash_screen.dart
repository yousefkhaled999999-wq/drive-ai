import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/motion.dart';
import 'onboarding_and_login_flow.dart';

/// 0 · Splash (about 3.5 s, tap to skip).
/// While the logo wakes up we check the saved token, then go to
/// Home (signed in + calibrated, online or not), Permissions (signed in,
/// not calibrated), Login (token refused) or Onboarding (no token).
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  static const _total = Duration(milliseconds: 3500);

  late final AnimationController _intro; // 0 -> 2000 ms of the intro
  late final AnimationController _hum; // lens glow 5 -> 10 -> 5 px
  late final AnimationController _exit; // 500 ms exit
  late final Future<Widget> _next;

  bool _ready = false;
  String? _wordmark; // DRIVE / GUARD glyphs from logo_lockup.svg
  static const double _eyeW = 180, _eyeH = 180 * 21 / 32;
  late String _eyeAwake, _eyeAsleep, _lens; // built from logo_mark.svg
  Timer? _autoExit;
  Timer? _humStart;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 2000));
    _hum = AnimationController(vsync: this, duration: const Duration(milliseconds: 2000));
    _exit = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
    _next = _decideNext();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadLogo());
  }

  Future<void> _loadLogo() async {
    // The eye comes from the logo mark: eye body (#FAFAFA), lens (#00BFFF)
    // and the driver (#0A0A0A). The mark's dark tile is dropped.
    final mark = await rootBundle.loadString('assets/logo/logo_mark.svg');
    final paths = RegExp(r'<path [^>]*/>').allMatches(mark).map((m) => m.group(0)!).toList();
    String svg(Iterable<String> p) =>
        '<svg width="$_eyeW" height="$_eyeH" viewBox="4 9.5 32 21" fill="none" '
        'xmlns="http://www.w3.org/2000/svg">${p.join()}</svg>';
    final noLens = paths.where((p) => !p.contains('#00BFFF'));
    _eyeAwake = svg(noLens);
    _eyeAsleep = svg(noLens.map((p) => p.replaceAll('#FAFAFA', '#3D3D3D')));
    _lens = svg(paths.where((p) => p.contains('#00BFFF')));
    // The wordmark is the second clip group of the lockup (x 50..122).
    final lockup = await rootBundle.loadString('assets/logo/logo_lockup.svg');
    final start = lockup.indexOf('<g clip-path="url(#clip1');
    if (start >= 0) {
      final end = lockup.indexOf('</g>', start);
      final paths = lockup.substring(start, end).replaceFirst(RegExp(r'<g [^>]*>'), '');
      _wordmark = '<svg width="72" height="34" viewBox="50 3 72 34" fill="none" '
          'xmlns="http://www.w3.org/2000/svg">$paths</svg>';
    }
    if (!mounted) return;
    setState(() => _ready = true);
    if (Motion.reduced(context)) {
      _intro.value = 1;
    } else {
      _intro.forward();
      _humStart = Timer(const Duration(milliseconds: 1400), () {
        if (mounted) _hum.repeat();
      });
    }
    _autoExit = Timer(_total, _leave);
  }

  Future<Widget> _decideNext() async {
    switch (await ApiService.restoreSession()) {
      case SessionStatus.signedOut:
        return const OnboardingFlowScreen();
      case SessionStatus.expired:
        return LoginScreen(notice: ApiService.sessionExpiredMessage);
      case SessionStatus.online:
      case SessionStatus.offline:
        // Offline is fine: monitoring runs on the phone, not the server.
        return screenAfterSignIn(ApiService.currentUser);
    }
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    _autoExit?.cancel();
    _humStart?.cancel();
    final next = await _next;
    if (!mounted) return;
    await _exit.forward();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(fadeRoute(next));
  }

  @override
  void dispose() {
    _autoExit?.cancel();
    _humStart?.cancel();
    _intro.dispose();
    _hum.dispose();
    _exit.dispose();
    super.dispose();
  }

  /// Lens flicker keyframes over 1000 ms starting at 300 ms.
  double _lensOpacity(double ms) {
    final t = ((ms - 300) / 1000).clamp(0.0, 1.0);
    if (ms < 300) return 0;
    const frames = [
      [0.00, 0.0], [0.12, 0.9], [0.16, 0.1], [0.30, 0.1], [0.34, 1.0],
      [0.38, 0.2], [0.62, 0.2], [0.66, 1.0], [1.00, 1.0],
    ];
    for (var i = 0; i < frames.length - 1; i++) {
      final a = frames[i], b = frames[i + 1];
      if (t <= b[0]) {
        final f = (t - a[0]) / (b[0] - a[0]);
        return a[1] + (b[1] - a[1]) * f;
      }
    }
    return 1;
  }

  double _seg(double ms, int start, int length, [Curve curve = Curves.linear]) {
    return curve.transform(((ms - start) / length).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColorsDark.bgCanvas,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _leave,
        child: AnimatedBuilder(
          animation: Listenable.merge([_intro, _hum, _exit]),
          builder: (context, _) {
            if (!_ready) return const SizedBox.expand();
            final ms = _intro.value * 2000;
            final exitT = Motion.splashExit.transform(_exit.value);
            final lens = _lensOpacity(ms);
            // Glow: 5 px, up to 14 px at 66% of the flicker, back to 5 px
            // at 100%; then the hum (5 -> 10 -> 5 px) from 1400 ms.
            final flick = ((ms - 300) / 1000).clamp(0.0, 1.0);
            final double glow;
            if (ms >= 1400) {
              glow = 5 + 5 * math.sin(_hum.value * math.pi);
            } else if (flick <= 0.62) {
              glow = 5;
            } else if (flick <= 0.66) {
              glow = 5 + 9 * (flick - 0.62) / 0.04;
            } else {
              glow = 14 - 9 * (flick - 0.66) / 0.34;
            }
            final body = _seg(ms, 950, 500);
            final bloom = _seg(ms, 950, 1400, Motion.easeOutSoft);
            final ring = _seg(ms, 1000, 1000, Motion.easeOut);
            final word = _seg(ms, 1150, 600, Motion.easeOutSoft);

            return Opacity(
              opacity: 1 - _seg(_exit.value * 500, 0, 450),
              child: Center(
                child: Transform.scale(
                  scale: 1 + 0.08 * exitT,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 300,
                        height: 260,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            // Blue bloom behind the eye: scales .6 -> 1 while
                            // fading in, then settles at .55.
                            Opacity(
                              opacity: bloom == 0
                                  ? 0
                                  : (bloom < 0.5 ? bloom * 2 : 1 - 0.45 * (bloom - 0.5) * 2),
                              child: Transform.scale(
                                scale: 0.6 + 0.4 * bloom,
                                child: Container(
                                  width: 260,
                                  height: 260,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    // rgba(0,191,255,.28) fading to clear.
                                    gradient: RadialGradient(
                                      colors: [Color(0x4700BFFF), Color(0x0000BFFF)],
                                      stops: [0, 0.7],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // Ring 120 px, scales .5 -> 2.6 while fading out.
                            if (ring > 0 && ring < 1)
                              Opacity(
                                opacity: 1 - ring,
                                child: Transform.scale(
                                  scale: 0.5 + 2.1 * ring,
                                  child: Container(
                                    width: 120,
                                    height: 120,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(color: const Color(0xB300BFFF), width: 1.5),
                                    ),
                                  ),
                                ),
                              ),
                            // The eye: asleep (grey) -> lens flickers on ->
                            // body turns white. The lens glow is drawn on top.
                            SizedBox(
                              width: _eyeW,
                              height: _eyeH,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  // Body #3D3D3D -> #FAFAFA (same shape, so a
                                  // cross-fade is the colour change).
                                  SvgPicture.string(_eyeAsleep, width: _eyeW, height: _eyeH),
                                  Opacity(
                                    opacity: body,
                                    child: SvgPicture.string(_eyeAwake, width: _eyeW, height: _eyeH),
                                  ),
                                  if (lens > 0) ...[
                                    Opacity(
                                      opacity: lens,
                                      child: ImageFiltered(
                                        imageFilter: ui.ImageFilter.blur(
                                          sigmaX: glow / 2,
                                          sigmaY: glow / 2,
                                          tileMode: TileMode.decal,
                                        ),
                                        child: SvgPicture.string(_lens, width: _eyeW, height: _eyeH),
                                      ),
                                    ),
                                    Opacity(
                                      opacity: lens,
                                      child: SvgPicture.string(_lens, width: _eyeW, height: _eyeH),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Transform.translate(
                        offset: const Offset(0, -50),
                        child: Opacity(
                          opacity: word,
                          child: Transform.translate(
                            offset: Offset(0, Motion.riseOffset * (1 - word)),
                            child: _wordmark != null
                                ? SvgPicture.string(_wordmark!, width: 112, height: 112 * 34 / 72)
                                : const Text(
                              'DRIVE\nGUARD',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Color(0xFFE6E6E6),
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 4.5,
                                height: 1.25,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
