import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:ai_engine/ai_engine.dart' show GuardLevel, GuardReason, GuardState;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:geolocator/geolocator.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../services/ai_session.dart';
import '../services/alarm_sound.dart';
import '../services/api_service.dart';
import '../services/trip_format.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../theme/motion.dart';
import 'top_trip_camera_preview.dart';
import 'trip_status_bar.dart';
import '../l10n/tr.dart';
import '../widgets/flip_in_rtl.dart';
import '../services/local_prefs.dart';
class TripTimerController {
  static final Stopwatch _stopwatch = Stopwatch();

  static Timer? _timer;

  static StreamSubscription<Position>? _positionSubscription;

  static DateTime? startedAt;
  static DateTime? endedAt;

  /// Local id of the running trip, fixed from [start]. The draft saves
  /// during the trip (ai_bridge.dart) and the final save use the same id,
  /// so they update one trip instead of making two.
  static String? tripId;

  /// Server-side trip id returned by POST /trips. Null when offline/not uploaded yet.
  static String? serverTripId;

  static Position? _lastPosition;

  static double _totalDistanceMeters = 0;

  static final List<TripEvent> _currentEvents = <TripEvent>[];

  static final ValueNotifier<int> elapsedSeconds =
      ValueNotifier<int>(0);

  static final ValueNotifier<double> distanceKm =
      ValueNotifier<double>(0);

  /// True from [start] until [stop].
  static bool get isRunning => _stopwatch.isRunning;

  static List<TripEvent> get events => List.unmodifiable(_currentEvents);

  static int get drowsyAlertsCount =>
      _currentEvents.where((e) => !e.isPhone).length;

  static int get phoneAlertsCount =>
      _currentEvents.where((e) => e.isPhone).length;

  /// [time]: when the event STARTED (the AI engine sends it). Default: now.
  static void recordEvent({
    required String type,
    double? durationSec,
    RiskLevel? severity,
    DateTime? time,
  }) {
    if (!isRunning && startedAt == null) return;
    _currentEvents.add(
      TripEvent(
        type: type.toUpperCase(),
        time: time ?? DateTime.now(),
        durationSec: durationSec,
        severity: severity,
      ),
    );
  }

  static Future<void> start() async {
    _timer?.cancel();

    final oldSubscription = _positionSubscription;
    _positionSubscription = null;

    if (oldSubscription != null) {
      await oldSubscription.cancel();
    }

    _stopwatch.reset();
    _stopwatch.start();

    startedAt = DateTime.now();
    endedAt = null;
    tripId = 'local_${startedAt!.millisecondsSinceEpoch}';
    serverTripId = null;

    elapsedSeconds.value = 0;
    distanceKm.value = 0;

    _totalDistanceMeters = 0;
    _lastPosition = null;
    _currentEvents.clear();

    _keepScreenOn(true);

    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (timer) async {
        elapsedSeconds.value =
            _stopwatch.elapsed.inSeconds;
      },
    );

    await startTracking();
  }

  static Trip buildTrip({required String status, String? uploadStatus}) {
    return Trip(
      id: tripId ?? '',
      status: status,
      startTime: startedAt,
      endTime: endedAt,
      distanceKm: distanceKm.value,
      drowsyCount: drowsyAlertsCount,
      phoneCount: phoneAlertsCount,
      uploadStatus: uploadStatus,
      serverTripId: serverTripId,
    );
  }

  static Future<void> syncStartToServer() async {
    final id = tripId;
    if (id == null) return;
    try {
      final created = await ApiService.uploadTrip(
        buildTrip(status: 'IN_PROGRESS', uploadStatus: 'PENDING'),
      );
      serverTripId = created.id;
    } catch (_) {
      // Offline or server unavailable: keep local trip and sync later.
    }
  }

  static Future<bool> syncEndToServer(Trip trip, List<TripEvent> events) async {
    try {
      final uploaded = await ApiService.uploadTrip(trip, events: events);
      final sid = uploaded.id.isNotEmpty ? uploaded.id : serverTripId;
      serverTripId = sid;
      if (sid != null && sid.isNotEmpty) {
        await ApiService.updateTrip(sid, {
          'status': trip.status,
          'startTime': trip.startTime?.toUtc().toIso8601String(),
          'endTime': trip.endTime?.toUtc().toIso8601String(),
          'distanceKm': trip.distanceKm,
          'drowsyCount': trip.drowsyCount,
          'phoneCount': trip.phoneCount,
        });
        await ApiService.addTripEvents(sid, events);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> startTracking() async {
    try {
      bool serviceEnabled =
          await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        return;
      }

      LocationPermission permission =
          await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }

      const locationSettings = LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
      );

      _positionSubscription =
          Geolocator.getPositionStream(
        locationSettings: locationSettings,
      ).listen(
        (Position position) {
          if (position.accuracy > 25) {
            return;
          }

          final previous = _lastPosition;
          _lastPosition = position;

          if (previous == null) {
            return;
          }

          final distance = Geolocator.distanceBetween(
            previous.latitude,
            previous.longitude,
            position.latitude,
            position.longitude,
          );

          // تجاهل حركة GPS الوهمية الصغيرة
          if (distance < 3) {
            return;
          }

          // تجاهل القفزات غير المنطقية
          final timeDifference = position.timestamp
              .difference(previous.timestamp)
              .inMilliseconds;

          if (timeDifference > 0) {
            final speed = distance /
                (timeDifference / 1000);

            final speedKmh = speed * 3.6;

            if (speedKmh > 120) {
              return;
            }
          }

          _totalDistanceMeters += distance;

          distanceKm.value =
              _totalDistanceMeters / 1000;
        },
        onError: (error) {
          debugPrint('GPS Error: $error');
        },
      );
    } catch (e) {
      debugPrint('Location Error: $e');
    }
  }

  /// Keeps the screen on for the whole trip. If the phone locked itself,
  /// the camera would stop, and so would monitoring.
  static void _keepScreenOn(bool on) {
    final change = on ? WakelockPlus.enable() : WakelockPlus.disable();
    unawaited(change.catchError((Object e) => debugPrint('Wakelock: $e')));
  }

  static void stop() {
    _stopwatch.stop();

    _keepScreenOn(false);

    endedAt = DateTime.now();

    _timer?.cancel();

    _timer = null;

    final subscription = _positionSubscription;
    _positionSubscription = null;

    if (subscription != null) {
      unawaited(subscription.cancel());
    }

    elapsedSeconds.value =
        _stopwatch.elapsed.inSeconds;
  }

  static String formatClock(DateTime? date) {
    if (date == null) return '--:--';

    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');

    return '$hour:$minute';
  }

  static String get durationText {
    return format(elapsedSeconds.value);
  }

  static String format(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final secs = seconds % 60;

    return '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}';
  }
}
// 09 Start Trip · Countdown
class StartTripCountdownScreen extends StatefulWidget {
  const StartTripCountdownScreen({super.key});

  @override
  State<StartTripCountdownScreen> createState() =>
      _StartTripCountdownScreenState();
}

class _StartTripCountdownScreenState extends State<StartTripCountdownScreen>
    with TickerProviderStateMixin {
  // 3 s for the numbers and the ring, then a 700 ms green flash.
  late final AnimationController _count =
      AnimationController(vsync: this, duration: const Duration(seconds: 3));
  late final AnimationController _flash =
      AnimationController(vsync: this, duration: ms(700));
  bool _cancelled = false;
  bool _tripStarted = false;
  bool _handedOver = false;

  @override
  void initState() {
    super.initState();
    // The engine starts here, so it is ready (and the face found) when the
    // trip starts.
    if (AiSession.enabled) unawaited(AiSession.start(calibration: false));
    _count.forward().whenComplete(_finish);
  }

  Future<void> _finish() async {
    if (!mounted || _cancelled) return;
    HapticFeedback.mediumImpact();
    _tripStarted = true;
    final started = TripTimerController.start();
    await _flash.forward();
    await started;
    if (!mounted || _cancelled) return;
    _handedOver = true;
    Navigator.of(context).pushReplacement(
      fadeRoute(const LiveMonitoringSafeScreen()),
    );
  }

  @override
  void dispose() {
    // Left during the green flash (Back or Cancel): the trip had already
    // started, so end it instead of leaving it running unseen.
    if (_tripStarted && !_handedOver) TripTimerController.stop();
    if (!_handedOver && AiSession.enabled) unawaited(AiSession.stop());
    _count.dispose();
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    return Scaffold(
      backgroundColor: AppColorsDark.bgCanvas,
      body: Stack(
        children: [
          Entrance(
            type: EntranceType.zoomIn,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.spaceLg,
                ),
                child: Column(
                  children: [
                    const Spacer(),
                    Text(
                      tr('Monitoring starts in'),
                      style: AppTextStyles.bodyLarge.copyWith(
                        color: AppColorsDark.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.spaceMd),
                    SizedBox(
                      width: 220,
                      height: 220,
                      child: AnimatedBuilder(
                        animation: _count,
                        builder: (context, _) {
                          final total = _count.value * 3;
                          final index = total.floor().clamp(0, 2);
                          final local = total - index; // 0..1 inside each second
                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              CustomPaint(
                                size: const Size(220, 220),
                                painter: _RingPainter(
                                  progress: _count.value,
                                  color: AppColorsDark.textPrimary,
                                  track: AppColorsDark.bgRaised,
                                  strokeWidth: 4,
                                ),
                              ),
                              _CountdownNumber(
                                number: 3 - index,
                                t: reduced ? 0.5 : local,
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: AppSpacing.spaceMd),
                    ValueListenableBuilder<GuardState?>(
                      valueListenable: AiSession.state,
                      builder: (context, state, _) {
                        // Without the engine the old text stays as it was.
                        final found = !AiSession.enabled || (state?.faceFound ?? false);
                        final color = found
                            ? AppColorsDark.safeDefault
                            : AppColorsDark.warningDefault;
                        return Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            LiveDot(color: color),
                            const SizedBox(width: 8),
                            Text(
                              found
                                  ? tr('Face found · camera ready')
                                  : tr('Looking for your face…'),
                              style: AppTextStyles.labelDefault.copyWith(color: color),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.spaceSm),
                    Text(
                      tr('Put your phone in the mount and look at the road.'),
                      textAlign: TextAlign.center,
                      style: AppTextStyles.bodySmall,
                    ),
                    const Spacer(),
                    PressScale(
                      child: SizedBox(
                        height: AppSizes.tapMin + 4,
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColorsDark.bgRaised,
                            foregroundColor: AppColorsDark.textPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                          ),
                          onPressed: () {
                            _cancelled = true;
                            _count.stop();
                            Navigator.of(context).pop();
                          },
                          child: Text(
                            tr('Cancel'),
                            style: AppTextStyles.bodyStrong,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.spaceLg),
                  ],
                ),
              ),
            ),
          ),
          // Green flash over the full screen at the end (opacity 0 -> 1 -> 0).
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _flash,
              builder: (context, _) {
                final v = _flash.value;
                final o = v < 0.5 ? v * 2 : (1 - v) * 2;
                return Container(
                  color: AppColorsDark.safeSolid.withValues(alpha: o * 0.9),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Each number enters from scale 1.8 with a 6 px blur, is sharp by 25%,
/// holds until 80%, then scales down to 0.6 while fading out.
class _CountdownNumber extends StatelessWidget {
  const _CountdownNumber({required this.number, required this.t});

  final int number;
  final double t;

  @override
  Widget build(BuildContext context) {
    double scale;
    double blur;
    double opacity;
    if (t < 0.25) {
      final e = Motion.easeOutSoft.transform(t / 0.25);
      scale = 1.8 - 0.8 * e;
      blur = 6 * (1 - e);
      opacity = e;
    } else if (t < 0.8) {
      scale = 1;
      blur = 0;
      opacity = 1;
    } else {
      final e = (t - 0.8) / 0.2;
      scale = 1 - 0.4 * e;
      blur = 0;
      opacity = 1 - e;
    }
    final text = Text(
      '$number',
      style: const TextStyle(
        fontFamily: AppTextStyles.fontFamily,
        fontFamilyFallback: AppTextStyles.fontFamilyFallback,
        fontWeight: FontWeight.w700,
        fontSize: 96,
        color: AppColorsDark.textPrimary,
      ),
    );
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: Transform.scale(
        scale: scale,
        child: blur > 0.1
            ? ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                child: text,
              )
            : text,
      ),
    );
  }
}

/// Circular progress ring that starts at 12 o'clock.
class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.color,
    required this.track,
    required this.strokeWidth,
  });

  final double progress;
  final Color color;
  final Color track;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: size.width / 2 - strokeWidth / 2,
    );
    final base = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawArc(rect, 0, 2 * math.pi, false, base);
    if (progress <= 0) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * progress, false, paint);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.progress != progress || old.color != color;
}

void _openStopHold(BuildContext context) {
  Navigator.of(context).push(fadeRoute(const StopTripHoldScreen()));
}

/// During a trip, the Back button opens "Hold to stop" instead of leaving:
/// a trip ends only on purpose, never by leaving it running unseen
/// (timer, GPS and the screen kept on).
class _TripBackGuard extends StatelessWidget {
  const _TripBackGuard({required this.child, this.onBack});

  final Widget child;

  /// What Back does; by default it opens the Stop trip screen.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        (onBack ?? () => _openStopHold(context))();
      },
      child: child,
    );
  }
}

/// Status icon: pop, then breathe, with two ripples behind it.
class _StatusIcon extends StatelessWidget {
  const _StatusIcon({required this.asset, required this.rippleColor});

  final String asset;
  final Color rippleColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 72,
      height: 72,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          RippleRing(size: 72, color: rippleColor, filled: true, delay: ms(800)),
          RippleRing(size: 72, color: rippleColor, filled: true, delay: ms(2000)),
          Entrance(
            type: EntranceType.pop,
            delay: ms(100),
            duration: ms(600),
            child: Breathe(
              delay: ms(1000),
              child: SvgPicture.asset(asset, width: 72, height: 72),
            ),
          ),
        ],
      ),
    );
  }
}

/// Trip time (rises at 350 ms) and "Hold to stop trip" (rises at 450 ms).
class _TripBottomPanel extends StatelessWidget {
  const _TripBottomPanel();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.spaceLg),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const SizedBox(height: 4),
          Entrance(
            delay: ms(350),
            child: Column(
              children: [
                Text(tr('TRIP TIME'), style: AppTextStyles.overline),
                const SizedBox(height: 4),
                ValueListenableBuilder<int>(
                  valueListenable: TripTimerController.elapsedSeconds,
                  builder: (context, seconds, child) {
                    return Text(
                      TripTimerController.format(seconds),
                      style: AppTextStyles.displayTimer.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          Entrance(
            delay: ms(450),
            child: PressScale(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openStopHold(context),
                onLongPress: () => _openStopHold(context),
                child: Container(
                  height: AppSizes.tapMin + 4,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: AppColorsDark.bgRaised,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: AppColorsDark.borderDefault),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SvgPicture.asset(
                        'assets/icons/ic_stop.svg',
                        width: 14,
                        height: 14,
                        colorFilter: const ColorFilter.mode(
                          AppColorsDark.dangerDefault,
                          BlendMode.srcIn,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        tr('Hold to stop trip'),
                        style: AppTextStyles.bodyStrong,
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
}

/// The 4 trip screens the engine moves between.
enum _TripScreen { safe, warning, drowsy, phone }

_TripScreen _screenFor(GuardLevel level) => switch (level) {
      GuardLevel.warning => _TripScreen.warning,
      GuardLevel.drowsy || GuardLevel.critical => _TripScreen.drowsy,
      GuardLevel.phone => _TripScreen.phone,
      GuardLevel.safe || GuardLevel.calibrating => _TripScreen.safe,
    };

Widget _tripScreenWidget(_TripScreen screen) => switch (screen) {
      _TripScreen.safe => const LiveMonitoringSafeScreen(),
      _TripScreen.warning => const LiveMonitoringWarningScreen(),
      _TripScreen.drowsy => const AlertDrowsinessScreen(),
      _TripScreen.phone => const AlertPhoneUseScreen(),
    };

/// With the AI engine on: opens the trip screen that matches the engine's
/// level (Safe, Warning, Drowsiness alert, Phone alert) in place of
/// [current], as soon as the level changes. Without the engine: just [child].
class _FollowGuardLevel extends StatefulWidget {
  const _FollowGuardLevel({required this.current, required this.child});

  final _TripScreen current;
  final Widget child;

  @override
  State<_FollowGuardLevel> createState() => _FollowGuardLevelState();
}

class _FollowGuardLevelState extends State<_FollowGuardLevel> {
  bool _left = false;

  @override
  void initState() {
    super.initState();
    if (!AiSession.enabled) return;
    AiSession.state.addListener(_onState);
    // The level may already be another one (e.g. a warning during the
    // countdown).
    WidgetsBinding.instance.addPostFrameCallback((_) => _onState());
  }

  void _onState() {
    final state = AiSession.state.value;
    if (_left || !mounted || state == null) return;
    final want = _screenFor(state.level);
    if (want == widget.current) return;
    // Not while another screen is on top (e.g. "Hold to stop trip"): the
    // next state after it closes will do it.
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
    _left = true;
    Navigator.of(context).pushReplacement(fadeRoute(_tripScreenWidget(want)));
  }

  @override
  void dispose() {
    AiSession.state.removeListener(_onState);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The warning text for each reason (with the engine on).
String _warningText(GuardReason? reason) => switch (reason) {
      GuardReason.eyesClosed => tr('Your eyes are closing. Stay awake.'),
      GuardReason.headDown ||
      GuardReason.headBack ||
      GuardReason.headSide =>
        tr('Keep your head up. Look at the road.'),
      GuardReason.faceLost => tr('Your face is not visible. Look at the road.'),
      GuardReason.phone => tr('Put the phone down.'),
      _ => tr('Tired? Take a break soon.'),
    };

// 10 Live Monitoring · Safe
class LiveMonitoringSafeScreen extends StatefulWidget {
  const LiveMonitoringSafeScreen({super.key});

  @override
  State<LiveMonitoringSafeScreen> createState() =>
      _LiveMonitoringSafeScreenState();
}

class _LiveMonitoringSafeScreenState extends State<LiveMonitoringSafeScreen> {
  String _cameraStatus = 'Camera on · not recording'; // English; shown with tr

  @override
  Widget build(BuildContext context) {
    final bool isCameraActive = _cameraStatus.startsWith('Camera on');

    return _FollowGuardLevel(
      current: _TripScreen.safe,
      child: _TripBackGuard(
      child: Scaffold(
      backgroundColor: AppColorsDark.bgSurface,
      body: Column(
        children: [
          Expanded(
            flex: 6,
            child: Container(
              width: double.infinity,
              color: AppColorsDark.safeSolid,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.spaceLg),
                  child: Column(
                    children: [
                      Entrance(
                        type: EntranceType.fade,
                        delay: ms(100),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                SvgPicture.asset(
                                  'assets/icons/ic_camera.svg',
                                  width: 14,
                                  height: 14,
                                  colorFilter: ColorFilter.mode(
                                    isCameraActive
                                        ? AppColorsDark.textOnSafe
                                        : Colors.white70,
                                    BlendMode.srcIn,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  tr(_cameraStatus),
                                  style: AppTextStyles.caption.copyWith(
                                    color: isCameraActive
                                        ? AppColorsDark.textOnSafe
                                        : Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                            const TripCameraAndGpsRow(),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.spaceSm),
                      // Camera preview tile (92 x 120) in the top-right,
                      // pops in at 500 ms.
                      Align(
                        alignment: AlignmentDirectional.topEnd,
                        child: Entrance(
                          type: EntranceType.pop,
                          delay: ms(500),
                          child: TopTripCameraPreview(
                            size: 92,
                            height: 120,
                            onStatusChanged: (status) {
                              if (!mounted) return;
                              setState(() => _cameraStatus = status);
                            },
                          ),
                        ),
                      ),
                      const Spacer(),
                      const _StatusIcon(
                        asset: 'assets/icons/ic_status_safe.svg',
                        rippleColor: Color(0x38FFFFFF),
                      ),
                      const SizedBox(height: AppSpacing.spaceMd),
                      Entrance(
                        delay: ms(200),
                        child: Text(
                          tr('SAFE'),
                          style: AppTextStyles.displayAlert.copyWith(
                            color: AppColorsDark.textOnSafe,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.spaceXs),
                      Entrance(
                        delay: ms(300),
                        child: Text(
                          tr('Eyes on the road. Keep going.'),
                          style: AppTextStyles.bodyDefault.copyWith(
                            color: AppColorsDark.textOnSafe,
                          ),
                        ),
                      ),
                      const Spacer(),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const Expanded(flex: 4, child: _TripBottomPanel()),
        ],
      ),
      ),
      ),
    );
  }
}

// 11 Live Monitoring · Warning
class LiveMonitoringWarningScreen extends StatefulWidget {
  const LiveMonitoringWarningScreen({super.key});

  @override
  State<LiveMonitoringWarningScreen> createState() =>
      _LiveMonitoringWarningScreenState();
}

class _LiveMonitoringWarningScreenState
    extends State<LiveMonitoringWarningScreen> {
  @override
  void initState() {
    super.initState();
    HapticFeedback.lightImpact(); // one light tap
  }

  @override
  Widget build(BuildContext context) {
    return _FollowGuardLevel(
      current: _TripScreen.warning,
      child: _TripBackGuard(
      child: Scaffold(
      backgroundColor: AppColorsDark.bgSurface,
      body: Column(
        children: [
          Expanded(
            flex: 6,
            child: GestureDetector(
              // Demo only when the detection engine is off.
              onTap: AiSession.enabled ? null : () {
                Navigator.of(context).pushReplacement(
                  fadeRoute(const AlertDrowsinessScreen()),
                );
              },
              child: TweenAnimationBuilder<Color?>(
                // The status block cross-fades from green to amber (600 ms).
                tween: ColorTween(
                  begin: AppColorsDark.safeSolid,
                  end: AppColorsDark.warningSolid,
                ),
                duration: ms(600),
                builder: (context, color, child) => Container(
                  width: double.infinity,
                  color: color,
                  child: child,
                ),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.spaceLg),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                SvgPicture.asset(
                                  'assets/icons/ic_camera.svg',
                                  width: 14,
                                  height: 14,
                                  colorFilter: const ColorFilter.mode(
                                    AppColorsDark.textOnWarning,
                                    BlendMode.srcIn,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  tr('Camera on · not recording'),
                                  style: AppTextStyles.caption.copyWith(
                                    color: AppColorsDark.textOnWarning,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                SvgPicture.asset(
                                  'assets/icons/ic_map_pin.svg',
                                  width: 14,
                                  height: 14,
                                  colorFilter: const ColorFilter.mode(
                                    AppColorsDark.textOnWarning,
                                    BlendMode.srcIn,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'GPS',
                                  style: AppTextStyles.caption.copyWith(
                                    color: AppColorsDark.textOnWarning,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const Spacer(),
                        SizedBox(
                          width: 72,
                          height: 72,
                          child: Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.center,
                            children: [
                              RippleRing(
                                size: 72,
                                color: const Color(0x331F1F1F),
                                filled: true,
                                delay: ms(800),
                              ),
                              Entrance(
                                type: EntranceType.pop,
                                child: Loop(
                                  // Nudge: rotate ±9° -> ±6° -> ±2° over the
                                  // last 15% of a 2600 ms loop.
                                  duration: ms(2600),
                                  delay: ms(1000),
                                  child: SvgPicture.asset(
                                    'assets/icons/ic_status_warning.svg',
                                    width: 72,
                                    height: 72,
                                  ),
                                  builder: (context, t, child) {
                                    double deg = 0;
                                    if (t > 0.85) {
                                      final p = (t - 0.85) / 0.15;
                                      final amp = p < 0.33 ? 9 : (p < 0.66 ? 6 : 2);
                                      deg = amp * math.sin(p * math.pi * 6);
                                    }
                                    return Transform.rotate(
                                      angle: deg * math.pi / 180,
                                      child: child,
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.spaceMd),
                        Entrance(
                          type: EntranceType.pop,
                          delay: ms(200),
                          child: Text(
                            tr('WARNING'),
                            style: AppTextStyles.displayAlert.copyWith(
                              color: AppColorsDark.textOnWarning,
                              fontSize: 48,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.spaceXs),
                        Entrance(
                          delay: ms(350),
                          child: ValueListenableBuilder<GuardState?>(
                            valueListenable: AiSession.state,
                            builder: (context, state, _) => Text(
                              AiSession.enabled
                                  ? _warningText(state?.reason)
                                  : tr('Tired? Take a break soon.'),
                              textAlign: TextAlign.center,
                              style: AppTextStyles.bodyDefault.copyWith(
                                color: AppColorsDark.textOnWarning,
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const Expanded(flex: 4, child: _TripBottomPanel()),
        ],
      ),
      ),
      ),
    );
  }
}

/// Shared full-screen alert (12 drowsiness, 13 phone use).
/// The background pulses between two colors (900 ms), haptics repeat in
/// sync, and tapping anywhere dismisses it.
class _FullScreenAlert extends StatefulWidget {
  const _FullScreenAlert({
    required this.colorA,
    required this.colorB,
    required this.onColor,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.buttonText,
    required this.heavy,
  });

  final Color colorA;
  final Color colorB;
  final Color onColor;
  final Widget icon;
  final String title;
  final String subtitle;
  final String buttonText;
  final bool heavy;

  @override
  State<_FullScreenAlert> createState() => _FullScreenAlertState();
}

class _FullScreenAlertState extends State<_FullScreenAlert> {
  Timer? _haptics;
  bool _dismissed = false;
  /// With the AI engine on, ai_bridge.dart plays the sound, buzzes and
  /// records the event, and the alert closes by itself when the driver is
  /// fine again. This screen only shows it.
  bool get _engine => AiSession.enabled;

  @override
  void initState() {
    super.initState();
    if (_engine) return;
    TripTimerController.recordEvent(
      type: widget.heavy ? 'EYE_CLOSURE' : 'PHONE_USE',
      severity: widget.heavy ? RiskLevel.high : RiskLevel.medium,
    );
    _buzz();
    _haptics = Timer.periodic(ms(900), (_) => _buzz());
    AlarmSound.play(widget.heavy ? AlarmKind.drowsy : AlarmKind.phone);
  }

  void _buzz() {
    if (widget.heavy) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.mediumImpact();
    }
  }

  void _dismiss() {
    if (_dismissed || _engine) return;
    _dismissed = true;
    _haptics?.cancel();
    AlarmSound.stop();
    // Back to Live Monitoring · Safe (10b / 10c).
    Navigator.of(context).pushReplacement(
      fadeRoute(const LiveMonitoringSafeScreen()),
    );
  }

  @override
  void dispose() {
    _haptics?.cancel();
    if (!_engine) AlarmSound.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.onColor;
    // Back does what a tap does: stop the alarm, back to Safe. With the
    // engine on, Back opens "Hold to stop trip" like the other trip screens.
    return _FollowGuardLevel(
      current: widget.heavy ? _TripScreen.drowsy : _TripScreen.phone,
      child: _TripBackGuard(
      onBack: _engine ? null : _dismiss,
      child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _dismiss,
      child: Loop(
        duration: ms(900),
        reverse: true,
        keepWhenReduced: true,
        builder: (context, t, child) => Scaffold(
          backgroundColor: Color.lerp(widget.colorA, widget.colorB, t),
          body: child,
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spaceLg),
            child: Column(
              children: [
                const Spacer(),
                widget.icon,
                const SizedBox(height: AppSpacing.spaceLg),
                Entrance(
                  delay: ms(150),
                  duration: ms(450),
                  child: Loop(
                    // Shake every 2.4 s within 70-90% of each loop.
                    duration: ms(2400),
                    delay: ms(600),
                    child: Text(
                      widget.title,
                      textAlign: TextAlign.center,
                      style: AppTextStyles.displayAlert.copyWith(color: on),
                    ),
                    builder: (context, t, child) {
                      double dx = 0;
                      if (t > 0.7 && t < 0.9) {
                        final p = (t - 0.7) / 0.2;
                        final amp = p < 0.33 ? 8 : (p < 0.66 ? 6 : 2);
                        dx = amp * math.sin(p * math.pi * 6);
                      }
                      return Transform.translate(offset: Offset(dx, 0), child: child);
                    },
                  ),
                ),
                const SizedBox(height: AppSpacing.spaceXs),
                Entrance(
                  delay: ms(250),
                  child: Text(
                    widget.subtitle,
                    style: AppTextStyles.bodyLarge.copyWith(
                      color: on,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.spaceMd),
                Entrance(
                  type: EntranceType.fade,
                  delay: ms(400),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Loop(
                        duration: ms(700),
                        reverse: true,
                        child: SvgPicture.asset(
                          'assets/icons/ic_volume.svg',
                          width: 16,
                          height: 16,
                          colorFilter: ColorFilter.mode(on, BlendMode.srcIn),
                        ),
                        builder: (context, t, child) =>
                            Transform.scale(scale: 1 + 0.06 * t, child: child),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        tr('Alarm playing'),
                        style: AppTextStyles.labelDefault.copyWith(color: on),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (!_engine) ...[
                Entrance(
                  delay: ms(400),
                  child: PressScale(
                    child: SizedBox(
                      height: AppSizes.tapLarge,
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: on,
                          foregroundColor: widget.colorA,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                        ),
                        onPressed: _dismiss,
                        child: Text(
                          widget.buttonText,
                          style: AppTextStyles.labelLarge.copyWith(
                            color: widget.colorA,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.spaceSm),
                Entrance(
                  type: EntranceType.fade,
                  delay: ms(800),
                  child: Text(
                    tr('Or tap anywhere to stop the alarm'),
                    style: AppTextStyles.caption.copyWith(
                      color: on.withValues(alpha: 0.9),
                    ),
                  ),
                ),
                ],
                const SizedBox(height: AppSpacing.spaceLg),
              ],
            ),
          ),
        ),
      ),
      ),
      ),
    );
  }
}

// 12 Alert · Drowsiness
class AlertDrowsinessScreen extends StatelessWidget {
  const AlertDrowsinessScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return _FullScreenAlert(
      colorA: AppColorsDark.alertDrowsyBg,
      colorB: const Color(0xFFA81E1E),
      onColor: AppColorsDark.alertOnDrowsy,
      title: tr('WAKE UP'),
      subtitle: tr('Pull over safely when you can.'),
      buttonText: tr("I'm awake"),
      heavy: true,
      icon: Entrance(
        type: EntranceType.pop,
        duration: ms(500),
        child: Loop(
          // Droop: translateY 0 -> 8 px with scaleY .85 (2200 ms).
          duration: ms(2200),
          delay: ms(700),
          child: SvgPicture.asset(
            'assets/icons/ic_eye_closed.svg',
            width: 84,
            height: 84,
            colorFilter: const ColorFilter.mode(
              AppColorsDark.alertOnDrowsy,
              BlendMode.srcIn,
            ),
          ),
          builder: (context, t, child) {
            final s = math.sin(t * math.pi);
            return Transform.translate(
              offset: Offset(0, 8 * s),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.diagonal3Values(1, 1 - 0.15 * s, 1),
                child: child,
              ),
            );
          },
        ),
      ),
    );
  }
}

// 13 Alert · Phone use
class AlertPhoneUseScreen extends StatelessWidget {
  const AlertPhoneUseScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return _FullScreenAlert(
      colorA: AppColorsDark.alertPhoneBg,
      colorB: const Color(0xFFF58800),
      onColor: AppColorsDark.alertOnPhone,
      title: tr('PHONE\nDOWN'),
      subtitle: tr('Eyes on the road.'),
      buttonText: tr('Got it'),
      heavy: false,
      icon: Entrance(
        type: EntranceType.pop,
        duration: ms(500),
        child: Loop(
          // Buzz: rotate ±10° five times in the first 55% of 1400 ms.
          duration: ms(1400),
          delay: ms(600),
          child: SvgPicture.asset(
            'assets/icons/ic_smartphone.svg',
            width: 84,
            height: 84,
            colorFilter: const ColorFilter.mode(
              AppColorsDark.alertOnPhone,
              BlendMode.srcIn,
            ),
          ),
          builder: (context, t, child) {
            final deg = t < 0.55 ? 10 * math.sin(t / 0.55 * math.pi * 10) : 0.0;
            return Transform.rotate(angle: deg * math.pi / 180, child: child);
          },
        ),
      ),
    );
  }
}

// 14 Stop Trip · Hold
// The ring fills linearly over 2 s while the finger is down.
// Release before 2 s: the ring goes back (200 ms) and you return to
// Live Monitoring. Complete: medium haptic, then the summary.
class StopTripHoldScreen extends StatefulWidget {
  const StopTripHoldScreen({super.key});

  @override
  State<StopTripHoldScreen> createState() => _StopTripHoldScreenState();
}

class _StopTripHoldScreenState extends State<StopTripHoldScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _hold = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
    reverseDuration: ms(200),
  );
  bool _pressed = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _hold.addStatusListener((status) {
      if (status == AnimationStatus.completed) _complete();
    });
  }

  void _down() {
    if (_done) return;
    setState(() => _pressed = true);
    _hold.forward();
  }

  Future<void> _up() async {
    if (_done) return;
    setState(() => _pressed = false);
    if (_hold.value > 0 && !_hold.isCompleted) {
      await _hold.reverse();
      if (mounted && !_done) Navigator.of(context).maybePop();
    }
  }
  Future<void> _complete() async {
    if (_done) return;
    _done = true;
    HapticFeedback.mediumImpact();
    if (AiSession.enabled) await AiSession.stop();
    TripTimerController.stop();

    final recordedEvents = List<TripEvent>.from(TripTimerController.events);
    final draftTrip = TripTimerController.buildTrip(
      status: 'ENDED',
      uploadStatus: 'PENDING',
    );

    // Best-effort upload to backend (create/update trip + events).
    final uploaded = await TripTimerController.syncEndToServer(draftTrip, recordedEvents);

    final savedTrip = await LocalTripStore.saveTrip(
      Trip(
        id: draftTrip.id,
        status: draftTrip.status,
        startTime: draftTrip.startTime,
        endTime: draftTrip.endTime,
        distanceKm: draftTrip.distanceKm,
        riskValue: draftTrip.riskValue,
        riskLevel: draftTrip.riskLevel,
        drowsyCount: draftTrip.drowsyCount,
        phoneCount: draftTrip.phoneCount,
        uploadStatus: uploaded ? 'UPLOADED' : 'PENDING',
        serverTripId: TripTimerController.serverTripId,
      ),
      events: recordedEvents,
    );

    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      fadeRoute(
        TripSummaryScreen(
          trip: savedTrip,
          localEvents: recordedEvents,
          uploadStatus: savedTrip.uploadStatus,
        ),
      ),
      (route) => route.isFirst,
    );
  }

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColorsDark.bgCanvas,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spaceLg),
          // Full width so everything is centred horizontally.
          child: SizedBox(
           width: double.infinity,
           child: Column(
            children: [
              const Spacer(),
              Entrance(
                child: Text(
                  tr('Keep holding to end the trip'),
                  textAlign: TextAlign.center,
                  style: AppTextStyles.headingH3,
                ),
              ),
              const SizedBox(height: AppSpacing.spaceXl),
              Listener(
                onPointerDown: (_) => _down(),
                onPointerUp: (_) => _up(),
                onPointerCancel: (_) => _up(),
                child: SizedBox(
                  width: 260,
                  height: 260,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      AnimatedBuilder(
                        animation: _hold,
                        builder: (context, _) => CustomPaint(
                          size: const Size(260, 260),
                          painter: _RingPainter(
                            progress: _hold.value,
                            color: AppColorsDark.dangerDefault,
                            track: AppColorsDark.dangerSubtle,
                            strokeWidth: 13,
                          ),
                        ),
                      ),
                      AnimatedScale(
                        scale: _pressed ? 0.95 : 1,
                        duration: ms(250),
                        curve: Motion.easeOutSoft,
                        child: Container(
                          width: 210,
                          height: 210,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColorsDark.dangerSolid,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SvgPicture.asset(
                                'assets/icons/ic_stop.svg',
                                width: 28,
                                height: 28,
                                colorFilter: const ColorFilter.mode(
                                  AppColorsDark.textOnDanger,
                                  BlendMode.srcIn,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.spaceXs),
                              Text(
                                tr('Stop trip'),
                                style: AppTextStyles.headingH3.copyWith(
                                  color: AppColorsDark.textOnDanger,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _pressed ? tr('Keep holding...') : tr('Press and hold'),
                                style: AppTextStyles.caption.copyWith(
                                  color: AppColorsDark.textOnDanger
                                      .withValues(alpha: 0.85),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.spaceLg),
              Text(
                tr('Release to keep driving'),
                style: AppTextStyles.bodySmall,
              ),
              const Spacer(),
              ValueListenableBuilder<int>(
                valueListenable: TripTimerController.elapsedSeconds,
                builder: (context, seconds, child) {
                  return Text(
                    tr('Trip time {time}', {'time': TripTimerController.format(seconds)}),
                    style: AppTextStyles.caption,
                  );
                },
              ),
              const SizedBox(height: AppSpacing.spaceLg),
            ],
           ),
          ),
        ),
      ),
    );
  }
}

// 15 Trip Summary Screen
//
// Two ways in:
// - From History / Home with a [trip]: loads GET /trips/{id} and
//   GET /trips/{id}/events (the score is worked out on the server).
// - Right after "Stop trip" (no [trip]): shows what the phone measured
//   (time and GPS distance). There is no score yet, because the trip can't
//   be uploaded until the backend adds POST /trips, so the screen says so
//   instead of claiming it was uploaded.
class TripSummaryScreen extends StatefulWidget {
  const TripSummaryScreen({super.key, this.trip, this.localEvents, this.uploadStatus});

  /// The trip from the list; null = the trip that just ended on this phone.
  final Trip? trip;

  /// Locally recorded alert events for a trip saved on this phone.
  final List<TripEvent>? localEvents;

  /// Local upload status for a just-ended trip: UPLOADED / PENDING.
  final String? uploadStatus;

  @override
  State<TripSummaryScreen> createState() => _TripSummaryScreenState();
}

class _SummaryData {
  _SummaryData(this.trip, this.events, {required this.fromServer, this.duration});

  final Trip trip;
  final List<TripEvent> events;
  final bool fromServer;
  final Duration? duration; // the phone's stopwatch (just-ended trip)
}

class _TripSummaryScreenState extends State<TripSummaryScreen> {
  late Future<_SummaryData> _data = _load();

  Future<_SummaryData> _load() async {
    final listed = widget.trip;
    if (listed == null) {
      return _SummaryData(
        Trip(
          id: '',
          status: 'ENDED',
          startTime: TripTimerController.startedAt,
          endTime: TripTimerController.endedAt,
          distanceKm: TripTimerController.distanceKm.value,
        ),
        const [],
        fromServer: false,
        duration: Duration(seconds: TripTimerController.elapsedSeconds.value),
      );
    }

    if (widget.localEvents != null || listed.id.startsWith('local_')) {
      final events =
          widget.localEvents ?? await LocalTripStore.getTripEvents(listed.id);
      return _SummaryData(
        listed,
        events,
        fromServer: false,
        duration: listed.duration,
      );
    }

    final results = await Future.wait([
      ApiService.getTrip(listed.id),
      // A trip still opens if only its events fail to load.
      ApiService.getTripEvents(listed.id).catchError((_) => <TripEvent>[]),
    ]);
    return _SummaryData(
      results[0] as Trip,
      results[1] as List<TripEvent>,
      fromServer: true,
    );
  }

  void _retry() => setState(() => _data = _load());

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColorsDark.bgCanvas,
      body: SafeArea(
        child: FutureBuilder<_SummaryData>(
          future: _data,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return _frame(
                subtitle: tripWhen(widget.trip?.startTime),
                child: const Padding(
                  padding: EdgeInsets.only(top: 160),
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
              );
            }
            if (snap.hasError) {
              final e = snap.error;
              return _frame(
                subtitle: tripWhen(widget.trip?.startTime),
                child: Padding(
                  padding: const EdgeInsets.only(top: 120),
                  child: Center(
                    child: Column(
                      children: [
                        Text(tr("Couldn't load this trip"), style: AppTextStyles.headingH3),
                        const SizedBox(height: AppSpacing.spaceXs),
                        Text(
                          e is ApiException
                              ? e.message
                              : tr('Something went wrong. Check your connection.'),
                          textAlign: TextAlign.center,
                          style: AppTextStyles.bodySmall,
                        ),
                        const SizedBox(height: AppSpacing.spaceLg),
                        OutlinedButton(
                          onPressed: _retry,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColorsDark.textPrimary,
                            side: const BorderSide(color: AppColorsDark.borderDefault),
                          ),
                          child: Text(tr('Try again')),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }
            final d = snap.data!;
            return _frame(
              subtitle: tripSpan(d.trip.startTime, d.trip.endTime),
              child: _body(d),
            );
          },
        ),
      ),
    );
  }

  Widget _frame({required String subtitle, required Widget child}) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: AppSpacing.spaceMd),
          Row(
            children: [
              GestureDetector(
                onTap: _close,
                behavior: HitTestBehavior.opaque,
                child: FlipInRtl(child: SvgPicture.asset(
                  'assets/icons/ic_chevron_left.svg',
                  width: 20,
                  height: 20,
                  colorFilter: const ColorFilter.mode(
                    AppColorsDark.textPrimary,
                    BlendMode.srcIn,
                  ),
                )),
              ),
              const SizedBox(width: AppSpacing.spaceXs),
              Text(tr('Trip summary'), style: AppTextStyles.headingH3),
            ],
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: AppTextStyles.caption),
          child,
        ],
      ),
    );
  }

  Widget _body(_SummaryData d) {
    final trip = d.trip;
    final score = trip.riskValue;
    final look = _SummaryRisk.of(trip.riskLevel);
    final duration = d.duration ?? trip.duration;

    // Counts: the trip's own totals, or counted from the events.
    final drowsyFromEvents = d.events.where((e) => !e.isPhone).length;
    final phoneFromEvents = d.events.where((e) => e.isPhone).length;
    final drowsy = math.max(trip.drowsyCount, drowsyFromEvents);
    final phone = math.max(trip.phoneCount, phoneFromEvents);
    final total = drowsy + phone;
    final hasLocalData = d.events.isNotEmpty || trip.id.startsWith('local_');
    final showAlerts = d.fromServer || hasLocalData;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.spaceLg),
        Center(
          child: Column(
            children: [
              SizedBox(
                width: 220,
                height: 115,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    // Arc fills 0 -> score and the number counts in sync,
                    // 1300 ms gaugeEase from 300 ms.
                    CountUp(
                      value: (score ?? 0).toDouble(),
                      delay: ms(300),
                      duration: ms(1300),
                      curve: Motion.gaugeEase,
                      builder: (context, v) => Stack(
                        alignment: Alignment.bottomCenter,
                        children: [
                          CustomPaint(
                            size: const Size(220, 110),
                            painter: _SemiCircleGaugePainter(
                              progress: v / 100,
                              trackColor: AppColorsDark.bgRaised,
                              progressColor: look.solid,
                              strokeWidth: 16,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              score == null ? '–' : '${v.round()}',
                              style: AppTextStyles.displayScore,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Entrance(
                type: EntranceType.fade,
                delay: ms(300),
                child: SizedBox(
                  width: 220,
                  child: Row(
                    // The arc fills left to right in every language.
                    textDirection: TextDirection.ltr,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('0', style: AppTextStyles.caption.copyWith(color: Colors.grey)),
                      Text('100', style: AppTextStyles.caption.copyWith(color: Colors.grey)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.spaceXs),
              Entrance(
                type: EntranceType.pop,
                delay: ms(1400),
                child: score == null
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColorsDark.bgRaised,
                          borderRadius: BorderRadius.circular(AppRadius.full),
                          border: Border.all(color: AppColorsDark.borderDefault),
                        ),
                        child: Text(
                          trip.inProgress ? tr('Trip in progress') : tr('Score after upload'),
                          style: AppTextStyles.caption.copyWith(
                            color: AppColorsDark.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    : Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: look.solid,
                          borderRadius: BorderRadius.circular(AppRadius.full),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              tr('{level} risk', {'level': tr(look.word)}),
                              style: AppTextStyles.caption.copyWith(
                                color: look.onSolid,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 4),
                            SvgPicture.asset(
                              look.icon,
                              width: 12,
                              height: 12,
                              colorFilter: ColorFilter.mode(look.onSolid, BlendMode.srcIn),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.spaceLg),
        Row(
          children: [
            Expanded(
              child: Entrance(
                delay: ms(450),
                child: _SummaryMetricBox(
                  value: duration == null ? '–' : durationClock(duration),
                  label: tr('Duration'),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.spaceXs),
            Expanded(
              child: Entrance(
                delay: ms(530),
                child: _SummaryMetricBox(
                  value: trip.distanceKm == null
                      ? '–'
                      : tr('{n} km', {'n': trip.distanceKm!.toStringAsFixed(d.fromServer ? 1 : 2)}),
                  label: tr('Distance'),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.spaceXs),
            Expanded(
              child: Entrance(
                delay: ms(610),
                child: _SummaryMetricBox(
                  value: showAlerts ? '$total' : '–',
                  
                  label: tr('Alerts'),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.spaceMd),
        Entrance(
          delay: ms(650),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.spaceMd),
            decoration: BoxDecoration(
              color: AppColorsDark.bgSurface,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: AppColorsDark.borderDefault),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Alerts by type'), style: AppTextStyles.bodyStrong),
                const SizedBox(height: AppSpacing.spaceMd),
                if (!d.fromServer)
                  Text(
                    tr('Alerts are counted on the server after the trip is uploaded.'),
                    style: AppTextStyles.caption,
                  )
                else if (total == 0)
                  Text(tr('No alerts on this trip. Nice driving.'), style: AppTextStyles.caption)
                else ...[
                  _AlertProgressRow(
                    iconAsset: 'assets/icons/ic_eye_closed.svg',
                    label: tr('Drowsiness'),
                    count: '$drowsy',
                    progress: drowsy / total,
                    color: AppColorsDark.dangerSolid,
                    growDelay: ms(900),
                  ),
                  const SizedBox(height: AppSpacing.spaceMd),
                  _AlertProgressRow(
                    iconAsset: 'assets/icons/ic_smartphone.svg',
                    label: tr('Phone use'),
                    count: '$phone',
                    progress: phone / total,
                    color: AppColorsDark.warningSolid,
                    growDelay: ms(1050),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.spaceMd),
        Text(tr('Timeline'), style: AppTextStyles.bodyStrong),
        const SizedBox(height: AppSpacing.spaceSm),
        ..._timeline(trip, d.events, duration),
        const SizedBox(height: AppSpacing.spaceMd),
        Entrance(
          delay: ms(1550),
          child: _uploadNote(d.fromServer),
        ),
        const SizedBox(height: AppSpacing.spaceLg),
        Entrance(
          delay: ms(500),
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
                onPressed: _close,
                child: Text(
                  tr('Done'),
                  style: AppTextStyles.bodyStrong.copyWith(color: AppColorsDark.textOnAccent),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.spaceLg),
      ],
    );
  }

  /// Start, every alert, end. Rows after the 8th don't wait any longer.
  List<Widget> _timeline(Trip trip, List<TripEvent> events, Duration? duration) {
    final rows = <Widget>[];
    var i = 0;
    int next() => math.min(i++, 8);

    rows.add(_TimelineRow(
      index: next(),
      time: clockText(trip.startTime),
      iconAsset: 'assets/icons/ic_play.svg',
      iconColor: AppColorsDark.textSecondary,
      title: tr('Trip started'),
      subtitle: trip.startTime == null ? '' : dayText(trip.startTime!),
    ));
    for (final e in events) {
      final style = _eventStyle(e);
      final parts = <String>[
        if (e.durationSec != null) tr('{n} s', {'n': e.durationSec!.toStringAsFixed(1)}),
        if (e.severity != null) tr('{level} severity', {'level': tr(_SummaryRisk.of(e.severity).word)}),
      ];
      rows.add(_TimelineRow(
        index: next(),
        time: clockText(e.time),
        iconAsset: style.$1,
        iconColor: style.$2,
        title: style.$3,
        subtitle: parts.join(' · '),
      ));
    }
    if (!trip.inProgress) {
      rows.add(_TimelineRow(
        index: next(),
        time: clockText(trip.endTime),
        iconAsset: 'assets/icons/ic_check_circle.svg',
        iconColor: AppColorsDark.safeDefault,
        title: tr('Trip ended'),
        subtitle: duration == null ? '' : durationText(duration),
      ));
    }
    return rows;
  }

  /// Icon, colour and title for an alert.
  (String, Color, String) _eventStyle(TripEvent e) {
    final color = switch (e.severity) {
      RiskLevel.high => AppColorsDark.dangerDefault,
      RiskLevel.medium => AppColorsDark.warningDefault,
      _ => AppColorsDark.textSecondary,
    };
    return switch (e.type) {
      'PHONE_USE' => ('assets/icons/ic_smartphone.svg', color, tr('Phone use')),
      'YAWN' => ('assets/icons/ic_eye_closed.svg', color, tr('Yawn')),
      'HEAD_NOD' => ('assets/icons/ic_eye_closed.svg', color, tr('Head nodding')),
      'EYE_CLOSURE' => ('assets/icons/ic_eye_closed.svg', color, tr('Eyes closed')),
      _ => ('assets/icons/ic_alert_triangle.svg', color, tr('Alert')),
    };
  }

  Widget _uploadNote(bool uploaded) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.spaceMd),
      decoration: BoxDecoration(
        color: AppColorsDark.bgSurface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColorsDark.borderDefault),
      ),
      child: Row(
        children: [
          Entrance(
            type: EntranceType.pop,
            delay: ms(1750),
            child: SvgPicture.asset(
              uploaded ? 'assets/icons/ic_check_circle.svg' : 'assets/icons/ic_smartphone.svg',
              width: 18,
              height: 18,
              colorFilter: const ColorFilter.mode(AppColorsDark.textPrimary, BlendMode.srcIn),
            ),
          ),
          const SizedBox(width: AppSpacing.spaceSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  uploaded ? tr('Trip summary uploaded') : tr('Not uploaded yet'),
                  style: AppTextStyles.labelDefault,
                ),
                Text(
                  uploaded
                      ? tr('Trip summary uploaded to server. No video left the phone.')
                      : tr('Saved on this phone. It will upload automatically when internet is back.'),
                  style: AppTextStyles.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Colours, icon and word for a risk level on the summary.
class _SummaryRisk {
  const _SummaryRisk(this.solid, this.onSolid, this.icon, this.word);

  final Color solid;
  final Color onSolid;
  final String icon;
  final String word;

  static _SummaryRisk of(RiskLevel? level) {
    switch (level) {
      case RiskLevel.high:
        return const _SummaryRisk(AppColorsDark.dangerSolid, AppColorsDark.textOnDanger,
            'assets/icons/ic_alert_triangle.svg', 'High');
      case RiskLevel.medium:
        return const _SummaryRisk(AppColorsDark.warningSolid, AppColorsDark.textOnWarning,
            'assets/icons/ic_alert_triangle.svg', 'Medium');
      case RiskLevel.low:
      case null:
        return const _SummaryRisk(AppColorsDark.safeSolid, AppColorsDark.textOnSafe,
            'assets/icons/ic_check_circle.svg', 'Low');
    }
  }
}

class _SummaryMetricBox extends StatelessWidget {
  final String value;
  final String label;

  const _SummaryMetricBox({required this.value, required this.label});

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
          Text(value, style: AppTextStyles.bodyStrong),
          const SizedBox(height: 2),
          Text(label, style: AppTextStyles.caption),
        ],
      ),
    );
  }
}

class _AlertProgressRow extends StatelessWidget {
  final String iconAsset;
  final String label;
  final String count;
  final double progress;
  final Color color;
  final Duration growDelay;

  const _AlertProgressRow({
    required this.iconAsset,
    required this.label,
    required this.count,
    required this.progress,
    required this.color,
    this.growDelay = Duration.zero,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            SvgPicture.asset(
              iconAsset,
              width: 14,
              height: 14,
              colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
            ),
            const SizedBox(width: 6),
            Text(label, style: AppTextStyles.labelDefault),
            const Spacer(),
            Text(count, style: AppTextStyles.labelDefault),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.full),
          child: Stack(
            children: [
              Container(height: 6, color: AppColorsDark.bgRaised),
              FractionallySizedBox(
                widthFactor: progress,
                child: GrowX(
                  delay: growDelay,
                  child: Container(height: 6, color: color),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TimelineRow extends StatelessWidget {
  final int index;
  final String time;
  final String iconAsset;
  final Color iconColor;
  final String title;
  final String subtitle;

  const _TimelineRow({
    required this.index,
    required this.time,
    required this.iconAsset,
    required this.iconColor,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    // Each item rises at 900 ms + i x 120 ms; its marker pops 100 ms later.
    final rowDelay = 900 + 120 * index;
    return Entrance(
      delay: ms(rowDelay),
      child: Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.spaceSm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 42,
            child: Text(time, style: AppTextStyles.caption),
          ),
          Entrance(
            type: EntranceType.pop,
            delay: ms(rowDelay + 100),
            child: Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColorsDark.bgSurface,
              border: Border.all(color: iconColor),
            ),
            child: Center(
              child: SvgPicture.asset(
                iconAsset,
                width: 12,
                height: 12,
                colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn),
              ),
            ),
          ),
          ),
          const SizedBox(width: AppSpacing.spaceSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.labelDefault),
                Text(subtitle, style: AppTextStyles.caption),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}
 class _SemiCircleGaugePainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color progressColor;
  final double strokeWidth;

  _SemiCircleGaugePainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height);
    final radius = (size.width - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    final progressPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    canvas.drawArc(rect, math.pi, math.pi, false, trackPaint);
    canvas.drawArc(rect, math.pi, math.pi * progress, false, progressPaint);
  }

  @override
  bool shouldRepaint(covariant _SemiCircleGaugePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.progressColor != progressColor;
  }
}
