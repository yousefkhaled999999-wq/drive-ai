import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../services/alarm_sound.dart';
import '../services/api_service.dart';
import '../services/trip_format.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../theme/motion.dart';
import '../widgets/app_bottom_nav.dart';
import 'trip_and_monitoring_flow.dart';
import 'onboarding_and_login_flow.dart';
import 'register_permissions_calibration_flow.dart';
import '../l10n/tr.dart';
import '../widgets/flip_in_rtl.dart';
import '../services/local_prefs.dart';


class MainDashboardShell extends StatefulWidget {
  const MainDashboardShell({super.key});

  @override
  State<MainDashboardShell> createState() => _MainDashboardShellState();
}

class _MainDashboardShellState extends State<MainDashboardShell> {
  int _selectedIndex = 0;
  int _homeVisits = 0; // bumps when the driver comes back to Home

  @override
  void initState() {
    super.initState();
    // The splash or login usually loaded the driver already. After an
    // offline start, try once more; a refused token sends the driver to
    // Login from inside ApiService.
    if (!ApiService.sessionVerified) {
      ApiService.loadMe().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColorsDark.bgCanvas,
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          HomeScreen(
            key: ValueKey('home-${ApiService.currentUser?.id}'),
            refreshToken: _homeVisits,
          ),
          // Rebuilt on each visit so the entrance plays once per visit.
          _selectedIndex == 1 ? const TripHistoryScreen() : const SizedBox(),
          _selectedIndex == 2 ? const SettingsScreen() : const SizedBox(),
        ],
      ),
      // The bottom nav slides up from below (500 ms, starts at 300 ms).
      bottomNavigationBar: _SlideUpOnce(
        child: AppBottomNav(
          currentIndex: _selectedIndex,
          onTap: (index) => setState(() {
            if (index == 0 && _selectedIndex != 0) _homeVisits++;
            _selectedIndex = index;
          }),
        ),
      ),
    );
  }
}

class _SlideUpOnce extends StatelessWidget {
  const _SlideUpOnce({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CountUp(
      value: 1,
      delay: ms(300),
      duration: ms(500),
      curve: Motion.easeOutSoft,
      builder: (context, t) => FractionalTranslation(
        translation: Offset(0, 1 - t),
        child: child,
      ),
    );
  }
}

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _greeting(DateTime now) {
  if (now.hour < 12) return tr('Good morning');
  if (now.hour < 18) return tr('Good afternoon');
  return tr('Good evening');
}

// 08 Home + 18 Manager Message Modal
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.refreshToken = 0});

  /// Changes each time Home is shown again, so the last trip reloads.
  final int refreshToken;

  void _showManagerMessage(BuildContext context) {
    final firstName = ApiService.currentUser?.firstName ?? 'there';
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColorsDark.bgSurface,
      barrierColor: Colors.black.withValues(alpha: 0.75),
      isScrollControlled: true,
      sheetAnimationStyle: AnimationStyle(
        duration: Motion.sheetUp,
        curve: Motion.easeOutSoft,
        reverseDuration: ms(300),
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.spaceLg,
            AppSpacing.spaceSm,
            AppSpacing.spaceLg,
            AppSpacing.spaceLg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColorsDark.borderStrong,
                    borderRadius: BorderRadius.circular(AppRadius.full),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.spaceLg),
              Entrance(
                delay: ms(450),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColorsDark.bgRaised,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColorsDark.borderDefault),
                      ),
                      child: Center(
                        child: Text('MA', style: AppTextStyles.labelDefault),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.spaceSm),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Mona Adel', style: AppTextStyles.bodyStrong),
                        Text(
                          tr('Fleet manager · Today, 09:12'),
                          style: AppTextStyles.caption,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.spaceMd),
              Entrance(
                delay: ms(520),
                child: Text(tr('A note about early shifts'), style: AppTextStyles.headingH3),
              ),
              const SizedBox(height: AppSpacing.spaceXs),
              Entrance(
                delay: ms(590),
                child: Text(
                  tr('Hi {name}, most of your alerts this week were before 8 AM. Please make sure you sleep at least 7 hours before the morning shift, and pull over if you feel tired. Thanks for driving safely.', {'name': firstName}),
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColorsDark.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.spaceMd),
              Entrance(
                delay: ms(660),
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.spaceSm),
                  decoration: BoxDecoration(
                    color: AppColorsDark.bgRaised,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: AppColorsDark.borderDefault),
                  ),
                  child: Row(
                    children: [
                      SvgPicture.asset(
                        'assets/icons/ic_eye_closed.svg',
                        width: 18,
                        height: 18,
                        colorFilter: const ColorFilter.mode(
                          AppColorsDark.textSecondary,
                          BlendMode.srcIn,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.spaceSm),
                      Expanded(
                        child: Text(
                          tr('Based on 11 drowsiness alerts this week, mostly before 8 AM.'),
                          style: AppTextStyles.caption,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.spaceLg),
              Entrance(
                delay: ms(730),
                child: PressScale(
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
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        tr("I've read it"),
                        style: AppTextStyles.bodyStrong.copyWith(
                          color: AppColorsDark.textOnAccent,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.spaceXs),
              Entrance(
                type: EntranceType.fade,
                delay: ms(900),
                child: Center(
                  child: Text(
                    tr('Confirm to start your next trip.'),
                    style: AppTextStyles.caption,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ApiService.currentUser;
    final now = DateTime.now();
    final dateLine =
        '${tr(_weekdays[now.weekday - 1])}${AppLanguage.isArabic ? '،' : ','} ${now.day} ${tr(_months[now.month - 1])} · '
        '${user?.companyName ?? tr('Private driver')}';

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spaceLg),
        child: Column(
          children: [
            const SizedBox(height: AppSpacing.spaceMd),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Entrance(
                        delay: ms(50),
                        child: Text(
                          user == null
                              ? _greeting(now)
                              : tr('{greeting}, {name}', {'greeting': _greeting(now), 'name': user.firstName}),
                          style: AppTextStyles.headingH2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Entrance(
                        delay: ms(120),
                        child: Text(dateLine, style: AppTextStyles.caption),
                      ),
                    ],
                  ),
                ),
                Entrance(
                  type: EntranceType.pop,
                  delay: ms(200),
                  child: PressScale(
                    child: GestureDetector(
                      onTap: () => _showManagerMessage(context),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColorsDark.bgSurface,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColorsDark.borderDefault),
                        ),
                        child: Center(
                          child: Text(
                            user?.initials ?? '',
                            style: AppTextStyles.caption.copyWith(
                              color: AppColorsDark.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.spaceLg),
            Entrance(
              delay: ms(200),
              child: _LastTripCard(key: ValueKey(refreshToken)),
            ),
            const Spacer(),
            const _StartTripButton(),
            const Spacer(),
            Entrance(
              type: EntranceType.fade,
              delay: ms(800),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SvgPicture.asset(
                    'assets/icons/ic_smartphone.svg',
                    width: 14,
                    height: 14,
                    colorFilter: const ColorFilter.mode(
                      AppColorsDark.textSecondary,
                      BlendMode.srcIn,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    tr('Mount your phone, camera facing you.'),
                    style: AppTextStyles.caption,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.spaceMd),
          ],
        ),
      ),
    );
  }
}

// ── Trip helpers shared by Home and History ──────────────────────────────

/// Colours, icon and words for a risk level.
class _RiskStyle {
  const _RiskStyle(this.subtle, this.text, this.border, this.icon, this.word);

  final Color subtle;
  final Color text;
  final Color border;
  final String icon;
  final String word; // Low / Medium / High

  static _RiskStyle of(RiskLevel? level) {
    switch (level) {
      case RiskLevel.high:
        return _RiskStyle(AppColorsDark.dangerSubtle, AppColorsDark.dangerDefault,
            AppColorsDark.dangerSolid, _riskHighIcon, tr('High'));
      case RiskLevel.medium:
        return const _RiskStyle(AppColorsDark.warningSubtle, AppColorsDark.warningDefault,
            AppColorsDark.warningSolid, 'assets/icons/ic_alert_triangle.svg', 'Medium');
      case RiskLevel.low:
      case null:
        return const _RiskStyle(AppColorsDark.safeSubtle, AppColorsDark.safeDefault,
            AppColorsDark.safeSolid, 'assets/icons/ic_check_circle.svg', 'Low');
    }
  }
}

/// "38 min · 34.2 km · 2 alerts" (the parts we have).
/// The backend keeps no place names, so there is no "A → B" route line.
String _tripDetails(Trip t) {
  if (t.inProgress) return tr('In progress');
  final parts = <String>[
    if (t.duration != null) durationText(t.duration!),
    if (t.distanceKm != null) tr('{n} km', {'n': t.distanceKm!.toStringAsFixed(1)}),
    t.alerts == 0 ? tr('No alerts') : t.alerts == 1 ? tr('1 alert') : tr('{n} alerts', {'n': t.alerts}),
  ];
  return parts.join(' · ');
}

/// Risk badge: "54 · Medium ⚠". Every badge is the same size so they line up.
class _RiskBadge extends StatelessWidget {
  const _RiskBadge({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final pending = trip.inProgress || trip.riskValue == null;
    final style = _RiskStyle.of(trip.riskLevel);
    final text = pending
        ? (trip.inProgress ? tr('Live') : tr('No score'))
        : '${trip.riskValue} · ${tr(style.word)}';
    final fg = pending ? AppColorsDark.textSecondary : style.text;
    final icon = style.icon == _riskHighIcon
        ? SvgPicture.string(_octagonOutlineSvg,
            width: 12, height: 12, colorFilter: ColorFilter.mode(fg, BlendMode.srcIn))
        : SvgPicture.asset(style.icon,
            width: 12, height: 12, colorFilter: ColorFilter.mode(fg, BlendMode.srcIn));
    return Container(
      width: _riskBadgeWidth,
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: pending ? AppColorsDark.bgRaised : style.subtle,
        borderRadius: BorderRadius.circular(AppRadius.full),
        border: Border.all(color: pending ? AppColorsDark.borderDefault : style.border),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, style: AppTextStyles.caption.copyWith(color: fg)),
            if (!pending) ...[const SizedBox(width: 4), icon],
          ],
        ),
      ),
    );
  }
}

/// "Couldn't load …" with a Try again button (History and Home).
String _loadErrorText(Object e) =>
    e is ApiException ? e.message : tr('Something went wrong. Check your connection.');

// ── 08 Home · Last trip card ─────────────────────────────────────────────

/// The "Last trip" card on Home, from `GET /trips` (the newest finished
/// trip). Shows loading, empty ("No trips yet") and error states too.
class _LastTripCard extends StatefulWidget {
  const _LastTripCard({super.key});

  @override
  State<_LastTripCard> createState() => _LastTripCardState();
}

class _LastTripCardState extends State<_LastTripCard> {
  late Future<List<Trip>> _trips = _loadTrips();

  Future<List<Trip>> _loadTrips() async {
    final localTrips = await LocalTripStore.getTrips();
    final deletedIds = await LocalTripStore.getDeletedTripIds();
    List<Trip> remoteTrips = const [];
    Object? remoteError;

    try {
      remoteTrips = await ApiService.getTrips();
    } catch (e) {
      remoteError = e;
    }

    if (remoteTrips.isEmpty && localTrips.isEmpty && remoteError != null) {
      throw remoteError;
    }

    final mergedById = <String, Trip>{};
    for (final t in [...remoteTrips, ...localTrips]) {
      if (t.id.isNotEmpty && deletedIds.contains(t.id)) continue;
      mergedById[t.id] = t;
    }

    final all = mergedById.values.toList()
      ..sort((a, b) {
        final aTime = a.startTime ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bTime = b.startTime ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bTime.compareTo(aTime);
      });
    return all;
  }

  void _retry() => setState(() => _trips = _loadTrips());

  Widget _shell({required Widget child, VoidCallback? onTap, bool chevron = false}) {
    final card = Container(
      constraints: const BoxConstraints(minHeight: 108),
      padding: const EdgeInsets.all(AppSpacing.spaceMd),
      decoration: BoxDecoration(
        color: AppColorsDark.bgSurface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColorsDark.borderDefault),
      ),
      child: Row(
        children: [
          Expanded(child: child),
          if (chevron)
            FlipInRtl(child: SvgPicture.asset(
              'assets/icons/ic_chevron_right.svg',
              width: 18,
              height: 18,
              colorFilter: const ColorFilter.mode(
                AppColorsDark.textSecondary,
                BlendMode.srcIn,
              ),
            )),
        ],
      ),
    );
    if (onTap == null) return card;
    return PressScale(child: GestureDetector(onTap: onTap, child: card));
  }

  Widget _text(String title, String subtitle, {Color? titleColor}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('LAST TRIP'), style: AppTextStyles.overline),
        const SizedBox(height: 2),
        Text(
          title,
          style: AppTextStyles.bodyStrong.copyWith(color: titleColor),
        ),
        const SizedBox(height: 2),
        Text(subtitle, style: AppTextStyles.caption),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Trip>>(
      future: _trips,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return _shell(
            child: Row(
              children: [
                const SizedBox(
                  width: 112,
                  height: 76,
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: AppColorsDark.textSecondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.spaceMd),
                Expanded(child: _text(tr('Loading…'), tr('Getting your trips'))),
              ],
            ),
          );
        }
        if (snap.hasError) {
          return _shell(
            onTap: _retry,
            child: _text(
              tr("Couldn't load your last trip"),
              tr('{error} · Tap to try again', {'error': _loadErrorText(snap.error!)}),
              titleColor: AppColorsDark.textPrimary,
            ),
          );
        }
        final finished = snap.data!.where((t) => !t.inProgress && t.riskValue != null);
        if (finished.isEmpty) {
          return _shell(
            child: _text(tr('No trips yet'), tr('Your first trip will show up here.')),
          );
        }
        final trip = finished.first;
        final style = _RiskStyle.of(trip.riskLevel);
        final value = trip.riskValue!;
        final title = [
          tr('{level} risk', {'level': tr(style.word)}),
          if (trip.duration != null) durationText(trip.duration!),
        ].join(' · ');
        return _shell(
          chevron: true,
          onTap: () => Navigator.of(context).push(fadeRoute(TripSummaryScreen(trip: trip))),
          child: Row(
            children: [
              // Arc fills 0 -> score with the number, 900 ms from 400 ms.
              CountUp(
                value: value.toDouble(),
                delay: ms(400),
                builder: (context, v) => _SemiCircleRiskGauge(
                  score: v.round(),
                  progressOverride: v / 100,
                  label: tr('{level} risk', {'level': tr(style.word)}),
                  activeColor: style.text,
                  labelDelay: ms(1100),
                  width: 112,
                  height: 76,
                  strokeWidth: 11,
                ),
              ),
              const SizedBox(width: AppSpacing.spaceMd),
              Expanded(child: _text(title, tripWhen(trip.startTime))),
            ],
          ),
        );
      },
    );
  }
}

/// 220 px Start trip button: pops in, breathing halo, two ripples, the car
/// bobs. On tap the car drives off to the right, then 09 Countdown opens.
class _StartTripButton extends StatefulWidget {
  const _StartTripButton();

  @override
  State<_StartTripButton> createState() => _StartTripButtonState();
}

class _StartTripButtonState extends State<_StartTripButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drive =
      AnimationController(vsync: this, duration: ms(1350));
  bool _busy = false;

  @override
  void dispose() {
    _drive.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_busy) return;
    _busy = true;
    HapticFeedback.lightImpact();
    if (!Motion.reduced(context)) {
      await _drive.forward();
    }
    if (!mounted) return;
    await Navigator.of(context).push(fadeRoute(const StartTripCountdownScreen()));
    if (!mounted) return;
    _drive.value = 0;
    _busy = false;
  }

  @override
  Widget build(BuildContext context) {
    const size = AppSizes.startButton;
    return Entrance(
      type: EntranceType.pop,
      delay: ms(350),
      duration: ms(700),
      child: SizedBox(
        width: size * 1.6,
        height: size * 1.6,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            // Soft green wave: blurred so it has no hard edge.
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: 10,
                sigmaY: 10,
                tileMode: TileMode.decal,
              ),
              child: RippleRing(
                size: size,
                color: AppColorsDark.safeSolid,
                filled: true,
                maxScale: 1.55,
                startOpacity: 0.22,
                delay: ms(1200),
              ),
            ),
            // Soft green wave: blurred so it has no hard edge.
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: 10,
                sigmaY: 10,
                tileMode: TileMode.decal,
              ),
              child: RippleRing(
                size: size,
                color: AppColorsDark.safeSolid,
                filled: true,
                maxScale: 1.55,
                startOpacity: 0.22,
                delay: ms(2400),
              ),
            ),
            PressScale(
              child: GestureDetector(
                onTap: _start,
                child: Loop(
                  // Halo: box-shadow 16 <-> 24 px, 2400 ms.
                  duration: Motion.breathe,
                  reverse: true,
                  builder: (context, t, child) => Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColorsDark.safeSubtle,
                      // Smooth breathing halo: two soft shadows, no hard ring.
                      boxShadow: [
                        BoxShadow(
                          color: AppColorsDark.safeSolid.withValues(alpha: 0.45),
                          blurRadius: 28 + 12 * t,
                          spreadRadius: 2,
                        ),
                        BoxShadow(
                          color: AppColorsDark.safeSolid.withValues(alpha: 0.18),
                          blurRadius: 70 + 20 * t,
                          spreadRadius: 12,
                        ),
                      ],
                    ),
                    child: child,
                  ),
                  child: Container(
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColorsDark.safeSolid,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 120,
                          height: 34,
                          child: AnimatedBuilder(
                            animation: _drive,
                            builder: (context, _) => _DrivingCar(t: _drive.value),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.spaceXs),
                        Text(
                          tr('Start trip'),
                          style: AppTextStyles.headingH3.copyWith(
                            color: AppColorsDark.textOnSafe,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr('Tap to begin'),
                          style: AppTextStyles.caption.copyWith(
                            color: AppColorsDark.textOnSafe.withValues(alpha: 0.85),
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
      ),
    );
  }
}

/// The car icon: bobs while idle; when [t] runs 0 -> 1 it shakes back
/// (rotate -3°) and drives off to the right with three speed lines.
class _DrivingCar extends StatelessWidget {
  const _DrivingCar({required this.t});

  final double t;

  @override
  Widget build(BuildContext context) {
    final car = SvgPicture.asset(
      'assets/icons/ic_car.svg',
      width: 34,
      height: 34,
      colorFilter: const ColorFilter.mode(
        AppColorsDark.textOnSafe,
        BlendMode.srcIn,
      ),
    );

    if (t == 0) {
      return Center(
        child: Loop(
          duration: Motion.breathe,
          child: car,
          builder: (context, v, child) => Transform.translate(
            offset: Offset(0, -4 * math.sin(v * math.pi)),
            child: child,
          ),
        ),
      );
    }

    // 1) Wind-up (0 -> 22%): the car rolls back 12 px, nose dipping 3°.
    // 2) Launch (22 -> 30%): the nose lifts (-4°) as it grips.
    // 3) Drive off (30 -> 100%): accelerates to the right and fades out,
    //    with three speed lines streaking out behind it.
    final ms = t * 1350;
    final back = Curves.easeOutCubic.transform((t / 0.22).clamp(0.0, 1.0));
    final launch = Curves.easeOut.transform(((t - 0.22) / 0.08).clamp(0.0, 1.0));
    final go = Motion.driveOff.transform(((t - 0.3) / 0.7).clamp(0.0, 1.0));
    final double dx = -12 * back + (190 + 12) * go;
    final double angle = t < 0.22
        ? 3 * back
        : 3 + (-4 - 3) * launch + 4 * go; // 3° -> -4° -> back to 0
    final double squash = t < 0.22 ? 1 - 0.05 * back : 0.95 + 0.05 * launch;
    final double opacity = 1 - ((go - 0.45) / 0.55).clamp(0.0, 1.0);
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        for (var i = 0; i < 3; i++)
          _speedLine(ms - 400 - i * 100, i),
        Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(dx, 0),
            child: Transform(
              alignment: Alignment.bottomCenter,
              transform: Matrix4.identity()
                ..rotateZ(angle * math.pi / 180)
                ..scaleByDouble(squash, 1, 1, 1),
              child: car,
            ),
          ),
        ),
      ],
    );
  }

  Widget _speedLine(double msNow, int i) {
    final p = (msNow / 700).clamp(0.0, 1.0);
    if (p <= 0 || p >= 1) return const SizedBox.shrink();
    return Positioned(
      left: 20 - 30 * p,
      top: 8.0 + i * 8,
      child: Opacity(
        opacity: 1 - p,
        child: Container(
          width: 18 + 14 * p,
          height: 2,
          decoration: BoxDecoration(
            color: AppColorsDark.textOnSafe,
            borderRadius: BorderRadius.circular(1),
          ),
        ),
      ),
    );
  }
}

// 16 Trip History Screen

/// One width for every risk badge (fits "54 · Medium" + icon).
const double _riskBadgeWidth = 112;

/// The High trip's icon. Its asset is a filled octagon, which reads as a
/// solid dot next to the outlined triangle / check, so the badge draws this
/// outlined octagon with "!" instead (same 2 px stroke as the others).
const String _riskHighIcon = 'assets/icons/ic_status_danger.svg';
const String _octagonOutlineSvg =
    '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" '
    'xmlns="http://www.w3.org/2000/svg">'
    '<path d="M8.1 2.5H15.9L21.5 8.1V15.9L15.9 21.5H8.1L2.5 15.9V8.1L8.1 2.5Z" '
    'stroke="#000" stroke-width="2" stroke-linejoin="round"/>'
    '<path d="M12 7.5V12.5" stroke="#000" stroke-width="2" stroke-linecap="round"/>'
    '<circle cx="12" cy="16.25" r="1.25" fill="#000"/></svg>';

/// 16 · Trip history, from `GET /trips`. Pull down to refresh.
/// The three cards on top cover the last 7 days.
class TripHistoryScreen extends StatefulWidget {
  const TripHistoryScreen({super.key});

  @override
  State<TripHistoryScreen> createState() => _TripHistoryScreenState();
}

class _TripHistoryScreenState extends State<TripHistoryScreen> {
  late Future<List<Trip>> _trips = _loadTrips();

  Future<List<Trip>> _loadTrips() async {
    final localTrips = await LocalTripStore.getTrips();
    final deletedIds = await LocalTripStore.getDeletedTripIds();
    List<Trip> remoteTrips = const [];
    Object? remoteError;

    try {
      remoteTrips = await ApiService.getTrips();
    } catch (e) {
      remoteError = e;
    }

    if (remoteTrips.isEmpty && localTrips.isEmpty && remoteError != null) {
      throw remoteError;
    }

    final mergedById = <String, Trip>{};
    for (final t in [...remoteTrips, ...localTrips]) {
      if (t.id.isNotEmpty && deletedIds.contains(t.id)) continue;
      mergedById[t.id] = t;
    }

    final all = mergedById.values.toList()
      ..sort((a, b) {
        final aTime = a.startTime ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bTime = b.startTime ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bTime.compareTo(aTime);
      });
    return all;
  }

  Future<void> _reload() async {
    final next = _loadTrips();
    setState(() => _trips = next);
    try {
      await next;
    } catch (_) {
      // The error state shows it.
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: AppSpacing.spaceMd),
            Entrance(
              delay: ms(50),
              child: Text(tr('Trip history'), style: AppTextStyles.headingH2),
            ),
            const SizedBox(height: AppSpacing.spaceMd),
            Expanded(
              child: FutureBuilder<List<Trip>>(
                future: _trips,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return Column(
                      children: [
                        _stats(null),
                        const Expanded(
                          child: Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: AppColorsDark.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  }
                  if (snap.hasError) {
                    return _message(
                      icon: 'assets/icons/ic_alert_triangle.svg',
                      title: tr("Couldn't load your trips"),
                      body: _loadErrorText(snap.error!),
                      action: tr('Try again'),
                    );
                  }
                  final trips = snap.data!;
                  return RefreshIndicator(
                    onRefresh: _reload,
                    color: AppColorsDark.textPrimary,
                    backgroundColor: AppColorsDark.bgSurface,
                    child: trips.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              _stats(trips),
                              const SizedBox(height: AppSpacing.space2xl),
                              _message(
                                icon: 'assets/icons/ic_route.svg',
                                title: tr('No trips yet'),
                                body: tr('Start a trip from Home. When it ends, it shows up here with its risk score.'),
                              ),
                            ],
                          )
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.only(bottom: AppSpacing.spaceLg),
                            itemCount: trips.length + 1,
                            separatorBuilder: (_, i) => SizedBox(
                              height: i == 0 ? AppSpacing.spaceMd : AppSpacing.spaceSm,
                            ),
                            itemBuilder: (context, i) => i == 0
                                ? _stats(trips)
                                : _row(trips[i - 1], i - 1),
                          ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Trips / average score / alerts over the last 7 days.
  /// [trips] null = still loading ("–").
  Widget _stats(List<Trip>? trips) {
    String count = '–', avg = '–', alerts = '–', avgLabel = tr('Avg score');
    if (trips != null) {
      final since = DateTime.now().subtract(const Duration(days: 7));
      final week = trips.where((t) => t.startTime != null && t.startTime!.isAfter(since)).toList();
      final scored = week.where((t) => t.riskValue != null).toList();
      count = '${week.length}';
      alerts = '${week.fold<int>(0, (s, t) => s + t.alerts)}';
      if (scored.isNotEmpty) {
        final mean = (scored.fold<int>(0, (s, t) => s + t.riskValue!) / scored.length).round();
        avg = '$mean';
        avgLabel = tr('Avg score · {level}', {'level': tr(_RiskStyle.of(Trip.levelFrom(null, mean)).word)});
      }
    }
    Widget card(int i, String value, String label) => Expanded(
          child: Entrance(
            delay: ms(120 + 70 * i),
            child: _StatCard(value: value, label: label),
          ),
        );
    return Row(
      children: [
        card(0, count, tr('Trips · 7 days')),
        const SizedBox(width: AppSpacing.spaceXs),
        card(1, avg, avgLabel),
        const SizedBox(width: AppSpacing.spaceXs),
        card(2, alerts, tr('Alerts · 7 days')),
      ],
    );
  }

  Widget _row(Trip trip, int index) {
    // Rows stagger in, but only the first screenful waits.
    final step = index < 6 ? index : 6;
    return Entrance(
      delay: ms(350 + 80 * step),
      child: PressScale.row(
        child: GestureDetector(
          onTap: () async {
            await Navigator.of(context).push(fadeRoute(TripSummaryScreen(trip: trip)));
            if (mounted) _reload();
          },
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.spaceMd),
            decoration: BoxDecoration(
              color: AppColorsDark.bgSurface,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: AppColorsDark.borderDefault),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tripWhen(trip.startTime), style: AppTextStyles.bodyStrong),
                      const SizedBox(height: 2),
                      Text(_tripDetails(trip), style: AppTextStyles.caption),
                      const SizedBox(height: AppSpacing.spaceXs),
                      Entrance(
                        type: EntranceType.pop,
                        delay: ms(600 + 80 * step),
                        child: _RiskBadge(trip: trip),
                      ),
                    ],
                  ),
                ),
                FlipInRtl(child: SvgPicture.asset(
                  'assets/icons/ic_chevron_right.svg',
                  width: 18,
                  height: 18,
                  colorFilter: const ColorFilter.mode(
                    AppColorsDark.textSecondary,
                    BlendMode.srcIn,
                  ),
                )),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Empty and error states.
  Widget _message({
    required String icon,
    required String title,
    required String body,
    String? action,
  }) {
    return Entrance(
      delay: ms(150),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spaceMd),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColorsDark.bgSurface,
                  border: Border.all(color: AppColorsDark.borderDefault),
                ),
                child: SvgPicture.asset(
                  icon,
                  width: 24,
                  height: 24,
                  colorFilter: const ColorFilter.mode(
                    AppColorsDark.textSecondary,
                    BlendMode.srcIn,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.spaceMd),
              Text(title, style: AppTextStyles.headingH3, textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.spaceXs),
              Text(body, style: AppTextStyles.bodySmall, textAlign: TextAlign.center),
              if (action != null) ...[
                const SizedBox(height: AppSpacing.spaceLg),
                OutlinedButton(
                  onPressed: _reload,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColorsDark.textPrimary,
                    side: const BorderSide(color: AppColorsDark.borderDefault),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                  ),
                  child: Text(action),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String value;
  final String label;

  const _StatCard({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.spaceSm),
      decoration: BoxDecoration(
        color: AppColorsDark.bgSurface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColorsDark.borderDefault),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: AppTextStyles.headingH3),
          const SizedBox(height: 2),
          Text(label, style: AppTextStyles.caption.copyWith(fontSize: 10)),
        ],
      ),
    );
  }
}

// 17 Settings Screen
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with SingleTickerProviderStateMixin {
  double _volume = AlarmSound.volume.value;
  bool _tripDataCleared = false;

  // Volume slider: fill grows and the thumb slides in, 900 ms from 350 ms.
  late final AnimationController _sliderIntro =
      AnimationController(vsync: this, duration: Motion.growX);
  Timer? _sliderTimer;
  bool _sliderStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sliderStarted) return;
    _sliderStarted = true;
    if (Motion.reduced(context)) {
      _sliderIntro.value = 1;
    } else {
      _sliderTimer = Timer(ms(350), () {
        if (mounted) _sliderIntro.forward();
      });
    }
  }

  @override
  void dispose() {
    _sliderTimer?.cancel();
    _sliderIntro.dispose();
    AlarmSound.stop(); // end a preview when leaving Settings
    super.dispose();
  }

  Future<void> _signOut() async {
    await ApiService.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      fadeRoute(const LoginScreen()),
      (route) => false,
    );
  }

  /// Saves the language; the whole app redraws in it (and flips to
  /// right-to-left for Arabic). The message is in the new language.
  void _setLanguage(BuildContext sheetContext, String code, String message) {
    Navigator.of(sheetContext).pop();
    if (code == AppLanguage.code.value) return;
    AppLanguage.set(code);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _showLanguagePicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColorsDark.bgSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.all(AppSpacing.spaceLg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('Language'), style: AppTextStyles.headingH3),
              const SizedBox(height: AppSpacing.spaceMd),
              _LanguageOptionTile(
                title: 'English',
                subtitle: tr('Default'),
                isSelected: !AppLanguage.isArabic,
                onTap: () => _setLanguage(sheetContext, 'en', 'Language set to English'),
              ),
              const SizedBox(height: AppSpacing.spaceXs),
              _LanguageOptionTile(
                title: 'العربية',
                subtitle: 'Arabic',
                isSelected: AppLanguage.isArabic,
                onTap: () => _setLanguage(sheetContext, 'ar', 'تم تغيير اللغة إلى العربية'),
              ),
            ],
          ),
        );
      },
    );
  }

  void _confirmDeleteTripData() {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppColorsDark.bgSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            side: const BorderSide(color: AppColorsDark.borderDefault),
          ),
          title: Text(tr('Delete my trip data'), style: AppTextStyles.headingH3),
          content: Text(
            tr('This will remove your stored trip summaries and alert history from this session. This action cannot be undone.'),
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColorsDark.textSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                tr('Cancel'),
                style: AppTextStyles.labelDefault.copyWith(
                  color: AppColorsDark.textSecondary,
                ),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColorsDark.dangerSolid,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                List<String> knownIds = const [];
                try {
                  final remote = await ApiService.getTrips();
                  knownIds = remote.map((t) => t.id).toList();
                } catch (_) {}

                await LocalTripStore.clearTrips(
                  userId: ApiService.currentUser?.id,
                  extraTripIdsToHide: knownIds,
                );

                if (!mounted) return;
                setState(() => _tripDataCleared = true);
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('Trip data deleted'))),
                );
              },
              child: Text(tr('Delete')),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: AppSpacing.spaceMd),
            ..._staggered([
              Text(tr('Settings'), style: AppTextStyles.headingH2),
              const SizedBox(height: AppSpacing.spaceLg),
              Text(tr('ALERTS'), style: AppTextStyles.overline),
              const SizedBox(height: AppSpacing.spaceSm),
              Row(
                children: [
                  SvgPicture.asset(
                    'assets/icons/ic_volume.svg',
                    width: 18,
                    height: 18,
                    colorFilter: const ColorFilter.mode(
                      AppColorsDark.textPrimary,
                      BlendMode.srcIn,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.spaceXs),
                  Text(tr('Alert volume'), style: AppTextStyles.bodyDefault),
                  const Spacer(),
                  Text(
                    '${(_volume * 100).round()}%',
                    style: AppTextStyles.bodyStrong,
                  ),
                ],
              ),
              AnimatedBuilder(
                animation: _sliderIntro,
                builder: (context, _) {
                  final t = Motion.easeOutSoft.transform(_sliderIntro.value);
                  final shown = _sliderIntro.isCompleted
                      ? _volume
                      : 0.6 + (_volume - 0.6) * t;
                  return Slider(
                    value: shown,
                    min: AlarmSound.minVolume,
                    max: AlarmSound.maxVolume,
                    activeColor: AppColorsDark.accentDefault,
                    inactiveColor: AppColorsDark.bgRaised,
                    onChanged: (v) {
                      _sliderIntro.value = 1;
                      setState(() => _volume = v);
                    },
                    // Save on release and let the driver hear the level.
                    onChangeEnd: (v) async {
                      await AlarmSound.setVolume(v);
                      AlarmSound.preview();
                    },
                  );
                },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('60%', style: AppTextStyles.caption),
                  Text('100%', style: AppTextStyles.caption),
                ],
              ),
              const SizedBox(height: AppSpacing.spaceLg),
              Text(tr('CAMERA'), style: AppTextStyles.overline),
              const SizedBox(height: AppSpacing.spaceXs),
              _SettingsRow(
                iconAsset: 'assets/icons/ic_camera.svg',
                title: tr('Recalibrate face'),
                onTap: () {
                  Navigator.of(context).push(
                    slideRoute(const CalibrationScreen(fromSettings: true)),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.spaceLg),
              Text(tr('LANGUAGE'), style: AppTextStyles.overline),
              const SizedBox(height: AppSpacing.spaceXs),
              _SettingsRow(
                iconAsset: 'assets/icons/ic_globe.svg',
                title: tr('Language'),
                trailingText: AppLanguage.isArabic ? 'العربية' : 'English',
                onTap: _showLanguagePicker,
              ),
              const SizedBox(height: AppSpacing.spaceLg),
              Text(tr('PRIVACY'), style: AppTextStyles.overline),
              const SizedBox(height: AppSpacing.spaceXs),
              _SettingsRow(
                iconAsset: 'assets/icons/ic_alert_triangle.svg',
                title: tr('Delete my trip data'),
                trailingText: _tripDataCleared ? tr('Cleared') : null,
                onTap: _confirmDeleteTripData,
              ),
              const SizedBox(height: AppSpacing.spaceLg),
              Text(tr('ACCOUNT'), style: AppTextStyles.overline),
              const SizedBox(height: AppSpacing.spaceXs),
              _SettingsRow(
                iconAsset: 'assets/icons/ic_logout.svg',
                title: tr('Sign out'),
                trailingText: ApiService.currentUser?.name,
                onTap: _signOut,
              ),
            ]),
            const SizedBox(height: AppSpacing.spaceLg),
          ],
        ),
      ),
    );
  }
}

/// Every top-level row rises one after another: 100 ms + i x 50 ms.
/// Spacers are not counted.
List<Widget> _staggered(List<Widget> children) {
  var i = 0;
  return [
    for (final child in children)
      if (child is SizedBox)
        child
      else
        Entrance(delay: ms(100 + 50 * i++), child: child),
  ];
}

class _LanguageOptionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isSelected;
  final VoidCallback onTap;

  const _LanguageOptionTile({
    required this.title,
    required this.subtitle,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.spaceMd,
          vertical: AppSpacing.spaceSm,
        ),
        decoration: BoxDecoration(
          color: isSelected ? AppColorsDark.bgRaised : AppColorsDark.bgCanvas,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: isSelected
                ? AppColorsDark.accentDefault
                : AppColorsDark.borderDefault,
          ),
        ),
        child: Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.bodyStrong),
                Text(subtitle, style: AppTextStyles.caption),
              ],
            ),
            const Spacer(),
            if (isSelected)
              const Icon(
                Icons.check_circle,
                color: AppColorsDark.accentDefault,
                size: 20,
              ),
          ],
        ),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  final String iconAsset;
  final String title;
  final String? trailingText;
  final VoidCallback? onTap;

  const _SettingsRow({
    required this.iconAsset,
    required this.title,
    this.trailingText,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressScale.row(
      child: GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.spaceMd,
          vertical: AppSpacing.spaceMd,
        ),
        decoration: BoxDecoration(
          color: AppColorsDark.bgSurface,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: AppColorsDark.borderDefault),
        ),
        child: Row(
          children: [
            SvgPicture.asset(
              iconAsset,
              width: 18,
              height: 18,
              colorFilter: const ColorFilter.mode(
                AppColorsDark.textSecondary,
                BlendMode.srcIn,
              ),
            ),
            const SizedBox(width: AppSpacing.spaceSm),
            Text(title, style: AppTextStyles.bodyDefault),
            const Spacer(),
            if (trailingText != null) ...[
              Text(trailingText!, style: AppTextStyles.caption),
              const SizedBox(width: 6),
            ],
            FlipInRtl(child: SvgPicture.asset(
              'assets/icons/ic_chevron_right.svg',
              width: 16,
              height: 16,
              colorFilter: const ColorFilter.mode(
                AppColorsDark.textSecondary,
                BlendMode.srcIn,
              ),
            )),
          ],
        ),
      ),
),
    );
  }
}

class _SemiCircleRiskGauge extends StatelessWidget {
  final int score;
  final String label;
  final Color activeColor;
  final Color trackColor;
  final double width;
  final double height;
  final double strokeWidth;
  final double? progressOverride;
  final Duration labelDelay;

  const _SemiCircleRiskGauge({
    required this.score,
    this.progressOverride,
    this.labelDelay = Duration.zero,
    this.label = 'Low risk',
    this.activeColor = const Color(0xFF58B957),
    this.trackColor = const Color(0xFF232624),
    this.width = 160,
    this.height = 105,
    this.strokeWidth = 14,
  });

  @override
  Widget build(BuildContext context) {
    final clampedScore = score.clamp(0, 100);
    final progress = (progressOverride ?? clampedScore / 100.0).clamp(0.0, 1.0);

    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _SemiCircleGaugePainter(
                progress: progress,
                activeColor: activeColor,
                trackColor: trackColor,
                strokeWidth: strokeWidth,
              ),
            ),
          ),
          Positioned(
            top: strokeWidth + 6,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$clampedScore',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    height: 3.5,
                  ),
                ),
                const SizedBox(height: 3),
                Entrance(
                  type: EntranceType.fade,
                  delay: labelDelay,
                  child: Text(
                  tr(label),
                  style: TextStyle(
                    color: activeColor,
                    fontSize: 9,
                    fontWeight: FontWeight.w500,
                    height: -4,
                  ),
                ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SemiCircleGaugePainter extends CustomPainter {
  final double progress;
  final Color activeColor;
  final Color trackColor;
  final double strokeWidth;

  _SemiCircleGaugePainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final radius = math.min(
      size.width / 2 - strokeWidth / 2,
      size.height - strokeWidth,
    );
    final center = Offset(size.width / 2, size.height - strokeWidth / 2);
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    canvas.drawArc(rect, math.pi, math.pi, false, trackPaint);

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    canvas.drawArc(rect, math.pi, math.pi * progress, false, activePaint);
  }

  @override
  bool shouldRepaint(covariant _SemiCircleGaugePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}