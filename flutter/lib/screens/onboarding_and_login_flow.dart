import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../theme/motion.dart';
import '../widgets/drive_guard_header_logo.dart';
import '../widgets/login_road_scene.dart';
import '../services/api_service.dart';
import '../services/local_prefs.dart';

import 'main_dashboard_and_tabs.dart';
import 'register_permissions_calibration_flow.dart';
import '../l10n/tr.dart';
import '../widgets/flip_in_rtl.dart';

class OnboardingFlowScreen extends StatefulWidget {
  const OnboardingFlowScreen({super.key});

  @override
  State<OnboardingFlowScreen> createState() =>
      _OnboardingFlowScreenState();
}

class _OnboardingFlowScreenState extends State<OnboardingFlowScreen> {
  final PageController _pageController = PageController();
  int _page = 0;

  void _goToPage(int index) {
    _pageController.animateToPage(
      index,
      duration: Motion.slide,
      curve: Motion.easeOutSoft,
    );
  }

  void _openLogin() {
    Navigator.of(context).pushReplacement(fadeRoute(const LoginScreen()));
  }

  void _openRegister() {
    Navigator.of(context).pushReplacement(fadeRoute(const RegisterScreen()));
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColorsDark.bgCanvas,
      body: SafeArea(
        child: PageView(
          controller: _pageController,
          physics: const BouncingScrollPhysics(),
          onPageChanged: (index) => setState(() => _page = index),
          children: [
            _OnboardingStepLayout(
              key: const ValueKey('step0'),
              showSkip: true,
              onSkip: () => _goToPage(2),
              activeIndex: 0,
              currentIndex: _page,
              title: tr('Stay alert on every drive'),
              description:
                  tr("Your phone's front camera watches your eyes, head and hands while you drive."),
              primaryButtonText: tr('Next'),
              onPrimaryPressed: () => _goToPage(1),
              centerVisual: const _StayAlertVisual(),
            ),
            _OnboardingStepLayout(
              key: const ValueKey('step1'),
              showSkip: true,
              onSkip: () => _goToPage(2),
              activeIndex: 1,
              currentIndex: _page,
              title: tr('An alarm within 2 seconds'),
              description:
                  tr('Eyes closing, head nodding or a phone in your hand triggers a loud alarm right away.'),
              primaryButtonText: tr('Next'),
              onPrimaryPressed: () => _goToPage(2),
              centerVisual: const _AlarmVisual(),
            ),
            _OnboardingStepLayout(
              key: const ValueKey('step2'),
              showSkip: false,
              activeIndex: 2,
              currentIndex: _page,
              title: tr('No video leaves your phone'),
              description:
                  tr('Video is checked on your phone and never saved. Only the trip summary is uploaded.'),
              primaryButtonText: tr('Get started'),
              onPrimaryPressed: _openRegister,
              bottomLinkPrefix: tr('Already have an account? '),
              bottomLinkActionText: tr('Sign in'),
              onBottomLinkTap: _openLogin,
              centerVisual: const _PrivacyVisual(),
            ),
          ],
        ),
      ),
    );
  }
}

// 01 · Stay alert: orbit rings, eye logo pop + blink, chips pop + float.
class _StayAlertVisual extends StatelessWidget {
  const _StayAlertVisual();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 330,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Inner ring (150): breathes.
          Entrance(
            type: EntranceType.fade,
            delay: ms(300),
            child: Loop(
              duration: const Duration(milliseconds: 3000),
              child: const _RadarRing(size: 150, dashed: true),
              builder: (context, t, child) {
                final s = math.sin(t * math.pi);
                return Opacity(
                  opacity: 1 - 0.4 * s,
                  child: Transform.scale(scale: 1 + 0.04 * s, child: child),
                );
              },
            ),
          ),
          // Middle ring (240): turns in reverse every 40 s.
          Entrance(
            type: EntranceType.fade,
            delay: ms(200),
            child: Loop(
              duration: const Duration(seconds: 40),
              child: const _RadarRing(size: 240, dashed: true),
              builder: (context, t, child) =>
                  Transform.rotate(angle: -2 * math.pi * t, child: child),
            ),
          ),
          // Outer ring (330): turns every 60 s.
          Entrance(
            type: EntranceType.fade,
            delay: ms(100),
            child: Loop(
              duration: const Duration(seconds: 60),
              child: const _RadarRing(size: 330, dashed: true),
              builder: (context, t, child) =>
                  Transform.rotate(angle: 2 * math.pi * t, child: child),
            ),
          ),
          Entrance(
            type: EntranceType.pop,
            delay: ms(150),
            duration: ms(800),
            child: Loop(
              // Blink every 5 s: scaleY 1 -> .08 -> 1 in the last 10%.
              duration: const Duration(seconds: 5),
              delay: ms(1500),
              child: const _EyeLogo(width: 140),
              builder: (context, t, child) {
                double sy = 1;
                if (t > 0.9) {
                  final b = (t - 0.9) / 0.1;
                  sy = 1 - 0.92 * math.sin(b * math.pi);
                }
                return Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.diagonal3Values(1, sy, 1),
                  child: child,
                );
              },
            ),
          ),
          Positioned(
            top: 52,
            left: 22,
            child: Entrance(
              type: EntranceType.pop,
              delay: ms(550),
              child: FloatY(
                duration: ms(3200),
                child: _FloatingBadge(
                  dotColor: AppColorsDark.safeDefault,
                  iconAsset: 'assets/icons/ic_eye.svg',
                  label: tr('Eyes'),
                ),
              ),
            ),
          ),
          Positioned(
            top: 92,
            right: 14,
            child: Entrance(
              type: EntranceType.pop,
              delay: ms(750),
              child: FloatY(
                duration: ms(3600),
                child: _FloatingBadge(
                  dotColor: AppColorsDark.safeDefault,
                  iconAsset: 'assets/icons/ic_user.svg',
                  label: tr('Head'),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 52,
            right: 30,
            child: Entrance(
              type: EntranceType.pop,
              delay: ms(950),
              child: FloatY(
                duration: ms(3000),
                child: _FloatingBadge(
                  dotColor: AppColorsDark.textSecondary,
                  iconAsset: 'assets/icons/ic_smartphone.svg',
                  label: tr('Phone'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Only the eye + driver from the onboarding art (the PNG also has the rings
/// and chips baked in, which we draw live instead), clipped to the eye shape,
/// with the blue scan bar sweeping top <-> bottom.
class _EyeLogo extends StatelessWidget {
  const _EyeLogo({required this.width});

  final double width;

  // The eye's box inside the 1080 x 1080 art.
  static const _l = 240.0, _t = 350.0, _w = 600.0, _h = 380.0;

  @override
  Widget build(BuildContext context) {
    final k = width / _w;
    final h = _h * k;
    return SizedBox(
      width: width,
      height: h,
      child: ClipPath(
        clipper: _EyeClipper(),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              left: -_l * k,
              top: -_t * k,
              width: 1080 * k,
              height: 1080 * k,
              child: Image.asset('assets/images/onboarding_watch@3x.png'),
            ),
            Loop(
              duration: const Duration(milliseconds: 2400),
              reverse: true,
              child: Container(
                height: h * 0.22,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x0000BFFF), Color(0x5500BFFF), Color(0x0000BFFF)],
                  ),
                ),
              ),
              builder: (context, t, child) => Transform.translate(
                offset: Offset(0, (h * 1.0) * Curves.easeInOut.transform(t) - h * 0.11),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Almond (eye) shape: two arcs meeting at the left and right corners.
/// Almond (eye) shape: two arcs meeting at the left and right corners.
class _EyeClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    return Path()
      ..moveTo(0, h / 2)
      ..quadraticBezierTo(w / 2, -h * 0.52, w, h / 2)
      ..quadraticBezierTo(w / 2, h * 1.52, 0, h / 2)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

// 02 · An alarm within 2 seconds: a 4.2 s loop starting at 700 ms.
class _AlarmVisual extends StatelessWidget {
  const _AlarmVisual();

  static const _gray = AppColorsDark.textSecondary;
  static const _red = AppColorsDark.dangerDefault;

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spaceLg),
      child: Loop(
        duration: const Duration(milliseconds: 4200),
        delay: ms(700),
        builder: (context, t, _) {
          // Reduce Motion: show the final "alarm" frame.
          final msNow = reduced ? 2400.0 : t * 4200;
          final counting = (msNow / 2000).clamp(0.0, 1.0);
          final fired = msNow >= 2000;
          final afterFire = msNow - 2000;
          final shake = fired && afterFire < 450
              ? 5 * math.sin(afterFire / 450 * math.pi * 6) * (1 - afterFire / 450)
              : 0.0;
          final iconScale = fired
              ? (afterFire < 250
                  ? 1 + 0.25 * Motion.springBack.transform(afterFire / 250)
                  : 1.25)
              : 1.0;
          final color = Color.lerp(_gray, _red, counting)!;

          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Transform.translate(
                offset: Offset(shake, 0),
                child: Text(
                  tr('{n}s', {'n': (counting * 2).toStringAsFixed(1)}),
                  style: TextStyle(
                    fontFamily: AppTextStyles.fontFamily,
                    fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                    fontWeight: FontWeight.w700,
                    fontSize: 72,
                    height: 1.05,
                    color: fired ? _red : AppColorsDark.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.spaceXl),
              SizedBox(
                height: 30,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final track = box.maxWidth - 30;
                    return Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.centerLeft,
                      children: [
                        Positioned(
                          left: 0,
                          right: 30,
                          child: Container(height: 2, color: AppColorsDark.borderStrong),
                        ),
                        Positioned(
                          left: 0,
                          child: Container(
                            height: 2,
                            width: track * counting,
                            color: color,
                          ),
                        ),
                        Positioned(
                          left: track * counting - 4,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColorsDark.textPrimary,
                            ),
                          ),
                        ),
                        Positioned(
                          right: 0,
                          child: Stack(
                            alignment: Alignment.center,
                            clipBehavior: Clip.none,
                            children: [
                              if (fired && !reduced) ...[
                                _ring(afterFire, 0),
                                _ring(afterFire, 500),
                              ],
                              Transform.scale(
                                scale: iconScale,
                                child: Container(
                                  width: 30,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppColorsDark.dangerSolid,
                                    boxShadow: fired
                                        ? [
                                            BoxShadow(
                                              color: _red.withValues(
                                                alpha: 0.45 * (afterFire / 300).clamp(0.0, 1.0),
                                              ),
                                              blurRadius: 24,
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Center(
                                    child: SvgPicture.asset(
                                      'assets/icons/ic_volume.svg',
                                      width: 15,
                                      height: 15,
                                      colorFilter: const ColorFilter.mode(
                                        AppColorsDark.textOnDanger,
                                        BlendMode.srcIn,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.spaceXs),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    tr('Eyes close'),
                    style: AppTextStyles.caption.copyWith(
                      color: AppColorsDark.textSecondary,
                    ),
                  ),
                  Text(
                    tr('Alarm'),
                    style: AppTextStyles.caption.copyWith(
                      color: AppColorsDark.dangerDefault,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _ring(double afterFire, int offsetMs) {
    final r = ((afterFire - offsetMs) / 1000).clamp(0.0, 1.0);
    if (r <= 0 || r >= 1) return const SizedBox.shrink();
    final e = Motion.easeOut.transform(r);
    return IgnorePointer(
      child: Opacity(
        opacity: 0.6 * (1 - e),
        child: Transform.scale(
          scale: 1 + 2.2 * e,
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: _red, width: 2),
            ),
          ),
        ),
      ),
    );
  }
}

// 03 · No video leaves your phone: lock pop + ripples, upload loop.
class _PrivacyVisual extends StatelessWidget {
  const _PrivacyVisual();

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spaceMd),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                RippleRing(
                  size: 48,
                  color: AppColorsDark.safeDefault,
                  delay: ms(800),
                  duration: ms(2200),
                  maxScale: 2.0,
                  startOpacity: 0.5,
                ),
                RippleRing(
                  size: 48,
                  color: AppColorsDark.safeDefault,
                  delay: ms(1900),
                  duration: ms(2200),
                  maxScale: 2.0,
                  startOpacity: 0.5,
                ),
                Entrance(
                  type: EntranceType.pop,
                  delay: ms(100),
                  duration: ms(700),
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColorsDark.safeSolid,
                    ),
                    child: Center(
                      child: SvgPicture.asset(
                        'assets/icons/ic_lock.svg',
                        width: 22,
                        height: 22,
                        colorFilter: const ColorFilter.mode(
                          AppColorsDark.textOnSafe,
                          BlendMode.srcIn,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.spaceMd),
          Entrance(
            delay: ms(300),
            duration: ms(600),
            child: Container(
              decoration: BoxDecoration(
                color: AppColorsDark.bgSurface,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: AppColorsDark.borderDefault),
              ),
              child: Column(
                children: [
                  Entrance(
                    type: EntranceType.slideInRight,
                    delay: ms(450),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.spaceMd),
                      child: Row(
                        children: [
                          SvgPicture.asset(
                            'assets/icons/ic_camera.svg',
                            width: 18,
                            height: 18,
                            colorFilter: const ColorFilter.mode(
                              AppColorsDark.textSecondary,
                              BlendMode.srcIn,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.spaceSm),
                          Text(
                            tr('Video'),
                            style: AppTextStyles.bodyDefault.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const Spacer(),
                          SvgPicture.asset(
                            'assets/icons/ic_lock.svg',
                            width: 12,
                            height: 12,
                            colorFilter: const ColorFilter.mode(
                              AppColorsDark.safeDefault,
                              BlendMode.srcIn,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            tr('Stays on phone'),
                            style: AppTextStyles.caption.copyWith(
                              color: AppColorsDark.safeDefault,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: AppColorsDark.borderDefault),
                  Entrance(
                    type: EntranceType.slideInRight,
                    delay: ms(600),
                    child: Loop(
                      duration: ms(5200),
                      delay: ms(900),
                      builder: (context, t, _) {
                        // 0-2400 ms: upload 0 -> 100%. Then "Uploaded".
                        final msNow = reduced ? 5200.0 : t * 5200;
                        final p = (msNow / 2400).clamp(0.0, 1.0);
                        final done = msNow >= 2400;
                        final doneT = ((msNow - 2400) / 300).clamp(0.0, 1.0);
                        final barFade = 1 - ((msNow - 2400) / 400).clamp(0.0, 1.0);
                        final color = done
                            ? Color.lerp(AppColorsDark.textSecondary,
                                AppColorsDark.safeDefault, doneT)!
                            : AppColorsDark.textSecondary;
                        return Stack(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(AppSpacing.spaceMd),
                              child: Row(
                                children: [
                                  SvgPicture.asset(
                                    'assets/icons/ic_route.svg',
                                    width: 18,
                                    height: 18,
                                    colorFilter: const ColorFilter.mode(
                                      AppColorsDark.textSecondary,
                                      BlendMode.srcIn,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.spaceSm),
                                  Text(
                                    tr('Trip summary'),
                                    style: AppTextStyles.bodyDefault.copyWith(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (done)
                                    Opacity(
                                      opacity: doneT,
                                      child: SvgPicture.asset(
                                        'assets/icons/ic_check_circle.svg',
                                        width: 13,
                                        height: 13,
                                        colorFilter: ColorFilter.mode(
                                          color,
                                          BlendMode.srcIn,
                                        ),
                                      ),
                                    ),
                                  const SizedBox(width: 4),
                                  Text(
                                    done ? tr('Uploaded') : '${(p * 100).round()}%',
                                    style: AppTextStyles.caption.copyWith(
                                      color: color,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!reduced && barFade > 0)
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: Opacity(
                                  opacity: barFade,
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      widthFactor: p,
                                      child: Container(
                                        height: 2,
                                        color: AppColorsDark.safeDefault,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OnboardingStepLayout extends StatelessWidget {
  final bool showSkip;
  final VoidCallback? onSkip;
  final int activeIndex;
  final int currentIndex;
  final Widget centerVisual;
  final String title;
  final String description;
  final String primaryButtonText;
  final VoidCallback onPrimaryPressed;
  final String? bottomLinkPrefix;
  final String? bottomLinkActionText;
  final VoidCallback? onBottomLinkTap;

  const _OnboardingStepLayout({
    super.key,
    required this.showSkip,
    this.onSkip,
    required this.activeIndex,
    required this.currentIndex,
    required this.centerVisual,
    required this.title,
    required this.description,
    required this.primaryButtonText,
    required this.onPrimaryPressed,
    this.bottomLinkPrefix,
    this.bottomLinkActionText,
    this.onBottomLinkTap,
  });

  @override
  Widget build(BuildContext context) {
    final words = title.split(' ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DriveGuardHeaderLogo(
          showSkip: showSkip,
          onSkip: onSkip,
        ),
        Expanded(
          child: Center(child: centerVisual),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.spaceLg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Title rises word by word: 200 / 260 / 320 / 380 / 440 ms.
              Wrap(
                children: [
                  for (var i = 0; i < words.length; i++)
                    Entrance(
                      delay: ms(200 + 60 * i),
                      duration: ms(550),
                      child: Text(
                        i == words.length - 1 ? words[i] : '${words[i]} ',
                        style: AppTextStyles.headingH1,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.spaceSm),
              Entrance(
                delay: ms(550),
                duration: ms(600),
                child: Text(description, style: AppTextStyles.bodySmall),
              ),
              const SizedBox(height: AppSpacing.spaceLg),
              Row(
                children: List.generate(3, (index) {
                  final bool isActive = index == currentIndex;
                  final bool isDone = index < currentIndex;
                  return AnimatedContainer(
                    duration: Motion.screenDissolve * 2,
                    curve: Motion.easeOutSoft,
                    margin: const EdgeInsetsDirectional.only(end: 6),
                    width: isActive ? 32 : 16,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isActive
                          ? AppColorsDark.textPrimary
                          : isDone
                              ? const Color(0xFF737373)
                              : AppColorsDark.borderStrong,
                      borderRadius: BorderRadius.circular(AppRadius.full),
                    ),
                  );
                }),
              ),
              const SizedBox(height: AppSpacing.spaceLg),
              PressScale(
                child: Container(
                  decoration: activeIndex == 2
                      ? BoxDecoration(
                          borderRadius: BorderRadius.circular(AppRadius.md + 6),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x14FFFFFF),
                              spreadRadius: 6,
                            ),
                          ],
                        )
                      : null,
                  child: SizedBox(
                    height: AppSizes.tapMin + 4,
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColorsDark.accentDefault,
                        foregroundColor: AppColorsDark.textOnAccent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                        elevation: 0,
                      ),
                      onPressed: onPrimaryPressed,
                      child: Text(
                        primaryButtonText,
                        style: AppTextStyles.bodyStrong.copyWith(
                          color: AppColorsDark.textOnAccent,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (bottomLinkPrefix != null &&
                  bottomLinkActionText != null) ...[
                const SizedBox(height: AppSpacing.spaceMd),
                Entrance(
                  type: EntranceType.fade,
                  delay: ms(300),
                  duration: ms(450),
                  child: Center(
                    child: GestureDetector(
                      onTap: onBottomLinkTap,
                      child: RichText(
                        text: TextSpan(
                          style: AppTextStyles.caption.copyWith(
                            color: AppColorsDark.textSecondary,
                          ),
                          children: [
                            TextSpan(text: bottomLinkPrefix),
                            TextSpan(
                              text: bottomLinkActionText,
                              style: const TextStyle(
                                color: AppColorsDark.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.spaceLg),
            ],
          ),
        ),
      ],
    );
  }
}

class _RadarRing extends StatelessWidget {
  final double size;
  final bool dashed;

  const _RadarRing({required this.size, this.dashed = false});

  @override
  Widget build(BuildContext context) {
    final color = AppColorsDark.borderDefault.withValues(alpha: 0.7);
    if (dashed) {
      return CustomPaint(
        size: Size.square(size),
        painter: _DashedCirclePainter(color: color),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 1),
      ),
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  _DashedCirclePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final radius = size.width / 2;
    final center = Offset(radius, radius);
    const dashes = 60;
    const sweep = 2 * math.pi / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        i * sweep,
        sweep * 0.55,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCirclePainter old) => old.color != color;
}

class _FloatingBadge extends StatelessWidget {
  final Color dotColor;
  final String iconAsset;
  final String label;

  const _FloatingBadge({
    required this.dotColor,
    required this.iconAsset,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: AppColorsDark.bgSurface,
        borderRadius: BorderRadius.circular(AppRadius.full),
        border: Border.all(
          color: AppColorsDark.borderDefault,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LiveDot(color: dotColor, size: 6),
          const SizedBox(width: 6),
          SvgPicture.asset(
            iconAsset,
            width: 12,
            height: 12,
            colorFilter: const ColorFilter.mode(
              AppColorsDark.textPrimary,
              BlendMode.srcIn,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: AppColorsDark.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

// LOGIN SCREEN

/// Where a signed-in driver goes: Home if calibrated, else Permissions.
/// Home, or the permissions + face setup first if this phone hasn't done it.
/// [user] is null after an offline start with no saved profile.
Future<Widget> screenAfterSignIn(AppUser? user) async {
  final calibrated =
      (user?.hasFaceProfile ?? false) || await LocalPrefs.isCalibrated();
  return calibrated ? const MainDashboardShell() : const PermissionsScreen();
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.notice});

  /// Shown in place of the subtitle, e.g. why the driver was signed out.
  final String? notice;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}
class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  SubmitState _submit = SubmitState.idle;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _openForgotPassword() {
    Navigator.of(context).push(
      slideRoute(ForgotPasswordScreen(initialEmail: _emailController.text)),
    );
  }

  Future<void> _submitLogin() async {
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid || _submit != SubmitState.idle) return;

    setState(() => _submit = SubmitState.loading);

    try {
      final user = await withMinSpin(ApiService.login(
        email: _emailController.text,
        password: _passwordController.text,
      ));
      final next = await screenAfterSignIn(user);
      if (!mounted) return;
      setState(() => _submit = SubmitState.success);
      HapticFeedback.mediumImpact();
      await Future.delayed(ms(600));
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(fadeRoute(next), (_) => false);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submit = SubmitState.idle);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: AppColorsDark.dangerSolid,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColorsDark.bgCanvas,
      body: Stack(
        children: [
          Positioned(
            top: 40,
            left: 0,
            right: 0,
            height: 510,
            // The road fades in (1000 ms); the chip rides under the car and
            // pops on its own, not dimmed by the road's fade.
            child: LoginRoadScene(
              fadeIn: ms(1000),
              chip: Entrance(
                type: EntranceType.pop,
                delay: ms(600),
                duration: ms(600),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColorsDark.bgSurface.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(AppRadius.full),
                    border: Border.all(
                      color: const Color.fromARGB(231, 9, 9, 9),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const LiveDot(color: AppColorsDark.safeDefault),
                      const SizedBox(width: 6),
                      Text(
                        tr('Driver awake · Safe'),
                        style: AppTextStyles.caption.copyWith(
                          color: AppColorsDark.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  Entrance(
                    type: EntranceType.fade,
                    delay: ms(100),
                    duration: ms(600),
                    child: const DriveGuardHeaderLogo(),
                  ),
                  const SizedBox(height: 257),
                  Entrance(
                    delay: ms(250),
                    duration: ms(700),
                    child: Container(
                      margin: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.spaceMd,
                      ),
                      padding: const EdgeInsets.all(AppSpacing.spaceLg),
                      decoration: BoxDecoration(
                        color: AppColorsDark.bgSurface,
                        borderRadius: BorderRadius.circular(AppRadius.xl),
                        border: Border.all(
                          color: const Color.fromARGB(225, 14, 14, 14),
                        ),
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Entrance(
                              delay: ms(400),
                              child: Text(
                                tr('Welcome back'),
                                style: AppTextStyles.headingH2,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.space2xs),
                            Entrance(
                              delay: ms(480),
                              child: Text(
                                tr(widget.notice ??
                                    'Sign in to start monitoring your trips.'),
                                style: widget.notice == null
                                    ? AppTextStyles.bodySmall
                                    : AppTextStyles.bodySmall.copyWith(
                                        color: AppColorsDark.warningDefault,
                                      ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.spaceLg),
                            Entrance(
                              delay: ms(560),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr('Email'),
                                    style: AppTextStyles.labelDefault,
                                  ),
                                  const SizedBox(height: AppSpacing.spaceXs),
                                  _AppInputField(
                                    controller: _emailController,
                                    prefixIconAsset: 'assets/icons/ic_mail.svg',
                                    keyboardType: TextInputType.emailAddress,
                                    validator: (value) {
                                      final text = value?.trim() ?? '';
                                      if (text.isEmpty) {
                                        return tr('Please enter your email');
                                      }
                                      if (!text.contains('@') ||
                                          !text.contains('.')) {
                                        return tr('Enter a valid email address');
                                      }
                                      return null;
                                    },
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: AppSpacing.spaceMd),
                            Entrance(
                              delay: ms(640),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr('Password'),
                                    style: AppTextStyles.labelDefault,
                                  ),
                                  const SizedBox(height: AppSpacing.spaceXs),
                                  _AppInputField(
                                    controller: _passwordController,
                                    prefixIconAsset: 'assets/icons/ic_lock.svg',
                                    obscureText: _obscurePassword,
                                    suffixIcon: IconButton(
                                      onPressed: () {
                                        setState(() {
                                          _obscurePassword = !_obscurePassword;
                                        });
                                      },
                                      icon: Icon(
                                        _obscurePassword
                                            ? Icons.visibility_off_outlined
                                            : Icons.visibility_outlined,
                                        size: 18,
                                        color: AppColorsDark.textSecondary,
                                      ),
                                      tooltip: _obscurePassword
                                          ? tr('Show password')
                                          : tr('Hide password'),
                                    ),
                                    validator: (value) {
                                      if ((value ?? '').trim().isEmpty) {
                                        return tr('Please enter your password');
                                      }
                                      return null;
                                    },
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: AppSpacing.spaceSm),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: GestureDetector(
                                onTap: _openForgotPassword,
                                child: Text(
                                  tr('Forgot password?'),
                                  style: AppTextStyles.caption.copyWith(
                                    color: AppColorsDark.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.spaceMd),
                            Entrance(
                              delay: ms(720),
                              child: PressScale(
                                child: SizedBox(
                                  height: AppSizes.tapMin + 4,
                                  width: double.infinity,
                                  child: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColorsDark.accentDefault,
                                      foregroundColor: AppColorsDark.textOnAccent,
                                      disabledBackgroundColor:
                                          AppColorsDark.accentDefault,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          AppRadius.md,
                                        ),
                                      ),
                                      elevation: 0,
                                    ),
                                    onPressed: _submit == SubmitState.idle
                                        ? _submitLogin
                                        : null,
                                    child: SubmitButtonContent(
                                      state: _submit,
                                      color: AppColorsDark.textOnAccent,
                                      label: Text(
                                        tr('Sign in'),
                                        style: AppTextStyles.bodyStrong.copyWith(
                                          color: AppColorsDark.textOnAccent,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.spaceLg),
                            Entrance(
                              type: EntranceType.fade,
                              delay: ms(900),
                              child: Column(
                                children: [
                                  Center(
                                    child: GestureDetector(
                                      onTap: () {
                                        Navigator.of(context).push(
                                          slideRoute(const RegisterScreen()),
                                        );
                                      },
                                      child: RichText(
                                        text: TextSpan(
                                          style: AppTextStyles.caption.copyWith(
                                            color: AppColorsDark.textSecondary,
                                          ),
                                          children: [
                                            TextSpan(
                                              text: tr("Don't have an account? "),
                                            ),
                                            TextSpan(
                                              text: tr('Create one'),
                                              style: TextStyle(
                                                color: AppColorsDark.textPrimary,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.spaceXs),
                                  Center(
                                    child: Text(
                                      tr('By signing in you agree to our Terms and Privacy Policy.'),
                                      textAlign: TextAlign.center,
                                      style: AppTextStyles.caption.copyWith(
                                        fontSize: 11,
                                        color: AppColorsDark.textSecondary
                                            .withValues(alpha: 0.75),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: AppSpacing.spaceSm),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.spaceLg),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// FORGOT PASSWORD
//
// Two steps on one screen:
// 1. Email form -> "Send reset link" (spinner -> check, like every form).
// 2. "Check your email": the address it went to, "Back to sign in", and
//    "Resend" (locked for 30 s after each send).
// The backend answers 200 for any email, so step 2 never says whether the
// account exists.

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  static const _resendWait = 30;

  late final TextEditingController _email =
      TextEditingController(text: widget.initialEmail.trim());
  final _formKey = GlobalKey<FormState>();

  SubmitState _submit = SubmitState.idle;
  bool _sent = false;
  int _resendIn = 0;
  Timer? _resendTimer;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _email.dispose();
    super.dispose();
  }

  void _startResendTimer() {
    _resendTimer?.cancel();
    setState(() => _resendIn = _resendWait);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendIn--);
      if (_resendIn <= 0) t.cancel();
    });
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColorsDark.dangerSolid,
      ),
    );
  }

  Future<void> _send() async {
    if (_submit != SubmitState.idle) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() => _submit = SubmitState.loading);
    try {
      await withMinSpin(ApiService.forgotPassword(_email.text));
      if (!mounted) return;
      setState(() => _submit = SubmitState.success);
      HapticFeedback.mediumImpact();
      await Future.delayed(ms(600));
      if (!mounted) return;
      setState(() => _sent = true);
      _startResendTimer();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submit = SubmitState.idle);
      _showError(e.message);
    }
  }

  Future<void> _resend() async {
    if (_resendIn > 0) return;
    _startResendTimer();
    try {
      await ApiService.forgotPassword(_email.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('We sent the link again.'))),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      _resendTimer?.cancel();
      setState(() => _resendIn = 0);
      _showError(e.message);
    }
  }

  void _back() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColorsDark.bgCanvas,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: AppSpacing.spaceMd),
              GestureDetector(
                onTap: _back,
                behavior: HitTestBehavior.opaque,
                child: FlipInRtl(
                  child: SvgPicture.asset(
                    'assets/icons/ic_chevron_left.svg',
                    width: 22,
                    height: 22,
                    colorFilter: const ColorFilter.mode(
                      AppColorsDark.textPrimary,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.space2xl),
              AnimatedSwitcher(
                duration: Motion.screenDissolve,
                child: _sent ? _buildSent() : _buildForm(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The round icon at the top of both steps.
  Widget _badge(String asset, Color color) {
    return Container(
      width: 64,
      height: 64,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: SvgPicture.asset(
        asset,
        width: 28,
        height: 28,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      ),
    );
  }

  Widget _primaryButton({
    required VoidCallback? onPressed,
    required Widget child,
  }) {
    return PressScale(
      child: SizedBox(
        height: AppSizes.tapMin + 4,
        width: double.infinity,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColorsDark.accentDefault,
            foregroundColor: AppColorsDark.textOnAccent,
            disabledBackgroundColor: AppColorsDark.accentDefault,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            elevation: 0,
          ),
          onPressed: onPressed,
          child: child,
        ),
      ),
    );
  }

  Widget _buildForm() {
    return Form(
      key: _formKey,
      child: Column(
        key: const ValueKey('form'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Entrance(
            type: EntranceType.pop,
            delay: ms(60),
            child: _badge('assets/icons/ic_lock.svg', AppColorsDark.textPrimary),
          ),
          const SizedBox(height: AppSpacing.spaceLg),
          Entrance(
            delay: ms(120),
            child: Text(
              tr('Forgot password?'),
              style: AppTextStyles.headingH1,
            ),
          ),
          const SizedBox(height: AppSpacing.spaceXs),
          Entrance(
            delay: ms(190),
            child: Text(
              tr("Enter the email you signed up with and we'll send you a link to reset your password."),
              style: AppTextStyles.bodySmall,
            ),
          ),
          const SizedBox(height: AppSpacing.spaceXl),
          Entrance(
            delay: ms(260),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Email'), style: AppTextStyles.labelDefault),
                const SizedBox(height: AppSpacing.spaceXs),
                _AppInputField(
                  controller: _email,
                  prefixIconAsset: 'assets/icons/ic_mail.svg',
                  keyboardType: TextInputType.emailAddress,
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) return tr('Please enter your email');
                    if (!text.contains('@') || !text.contains('.')) {
                      return tr('Enter a valid email address');
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.spaceLg),
          Entrance(
            delay: ms(330),
            child: _primaryButton(
              onPressed: _submit == SubmitState.idle ? _send : null,
              child: SubmitButtonContent(
                state: _submit,
                color: AppColorsDark.textOnAccent,
                label: Text(
                  tr('Send reset link'),
                  style: AppTextStyles.bodyStrong.copyWith(
                    color: AppColorsDark.textOnAccent,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.spaceLg),
          Entrance(
            type: EntranceType.fade,
            delay: ms(450),
            child: Center(
              child: GestureDetector(
                onTap: _back,
                child: RichText(
                  text: TextSpan(
                    style: AppTextStyles.caption.copyWith(
                      color: AppColorsDark.textSecondary,
                    ),
                    children: [
                      TextSpan(text: tr('Remembered it? ')),
                      TextSpan(
                        text: tr('Sign in'),
                        style: TextStyle(
                          color: AppColorsDark.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSent() {
    final email = _email.text.trim();
    return Column(
      key: const ValueKey('sent'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Entrance(
          type: EntranceType.pop,
          child: _badge('assets/icons/ic_mail.svg', AppColorsDark.safeDefault),
        ),
        const SizedBox(height: AppSpacing.spaceLg),
        Entrance(
          delay: ms(80),
          child: Text(tr('Check your email'), style: AppTextStyles.headingH1),
        ),
        const SizedBox(height: AppSpacing.spaceXs),
        Entrance(
          delay: ms(150),
          child: RichText(
            text: TextSpan(
              style: AppTextStyles.bodySmall,
              children: [
                TextSpan(text: tr('If an account exists for ')),
                TextSpan(
                  text: email,
                  style: const TextStyle(
                    color: AppColorsDark.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: '${tr(", you'll get a link to reset your password.")} '
                      '${tr('It may take a minute, so check your spam folder too.')}',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.spaceXl),
        Entrance(
          delay: ms(230),
          child: _primaryButton(
            onPressed: _back,
            child: Text(
              tr('Back to sign in'),
              style: AppTextStyles.bodyStrong.copyWith(
                color: AppColorsDark.textOnAccent,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.spaceLg),
        Entrance(
          type: EntranceType.fade,
          delay: ms(350),
          child: Center(
            child: GestureDetector(
              onTap: _resendIn > 0 ? null : _resend,
              child: RichText(
                text: TextSpan(
                  style: AppTextStyles.caption.copyWith(
                    color: AppColorsDark.textSecondary,
                  ),
                  children: [
                    TextSpan(text: tr("Didn't get it? ")),
                    TextSpan(
                      text: _resendIn > 0
                          ? tr('Resend in {n}s', {'n': _resendIn})
                          : tr('Resend'),
                      style: TextStyle(
                        color: _resendIn > 0
                            ? AppColorsDark.textSecondary
                            : AppColorsDark.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.spaceSm),
        Center(
          child: TextButton(
            onPressed: () => setState(() {
              _sent = false;
              _submit = SubmitState.idle;
            }),
            child: Text(
              tr('Use a different email'),
              style: AppTextStyles.caption.copyWith(
                color: AppColorsDark.textSecondary,
                decoration: TextDecoration.underline,
                decorationColor: AppColorsDark.textSecondary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AppInputField extends StatelessWidget {
  final TextEditingController controller;
  final String prefixIconAsset;
  final Widget? suffixIcon;
  final bool obscureText;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;

  const _AppInputField({
    required this.controller,
    required this.prefixIconAsset,
    this.suffixIcon,
    this.obscureText = false,
    this.keyboardType,
    this.validator,
  });

 @override
Widget build(BuildContext context) {
  return TextFormField(
    controller: controller,
    obscureText: obscureText,
    keyboardType: keyboardType,
    validator: validator,
    style: AppTextStyles.bodySmall.copyWith(
      color: AppColorsDark.textPrimary,
    ),
    decoration: appInputDecoration(
      prefixIconAsset: prefixIconAsset,
      fillColor: AppColorsDark.bgRaised,
      suffixIcon: suffixIcon,
    ),
  );
}
}

InputDecoration appInputDecoration({
  required String prefixIconAsset,
  required Color fillColor,
  Widget? suffixIcon,
}) {
  OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    filled: true,
    fillColor: fillColor,
    contentPadding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.spaceMd,
      vertical: AppSpacing.spaceSm + 2,
    ),
    prefixIcon: Padding(
      padding: const EdgeInsets.all(12),
      child: SvgPicture.asset(
        prefixIconAsset,
        width: 16,
        height: 16,
        colorFilter: const ColorFilter.mode(
          AppColorsDark.textSecondary,
          BlendMode.srcIn,
        ),
      ),
    ),
    suffixIcon: suffixIcon,
    border: border(AppColorsDark.borderDefault),
    enabledBorder: border(AppColorsDark.borderDefault),
    focusedBorder: border(AppColorsDark.textPrimary, 1.5),
    errorBorder: border(AppColorsDark.dangerDefault),
    focusedErrorBorder: border(AppColorsDark.dangerDefault, 1.5),
  );
}

