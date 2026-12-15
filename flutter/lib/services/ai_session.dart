// The one AI engine of the app (GuardBrain + ai_bridge.dart), for the screens.
//
// Phase 2: the engine runs on FakeFrameSource (scripted scenarios), and only
// when the app is started with
//   flutter run --dart-define=AI_SOURCE=fake [--dart-define=AI_SCENARIO="short trip"]
// Without it (the default) every screen works exactly as before, so the app
// is not changed for anyone else until Phase 3 switches to the real camera
// (CameraFrameSource), the one-line change in [_source].
import 'dart:async';

import 'package:ai_engine/ai_engine.dart';
import 'package:flutter/foundation.dart';

import 'ai_bridge.dart';
import 'api_service.dart';

class AiSession {
  AiSession._();

  static const String _sourceName = String.fromEnvironment('AI_SOURCE');
  static const String _scenarioName =
      String.fromEnvironment('AI_SCENARIO', defaultValue: 'short trip');

  /// The screens follow the engine (else they keep their old demo behavior).
  static bool get enabled => _sourceName == 'fake';

  /// The last state of the engine, null when it is not running.
  static final ValueNotifier<GuardState?> state = ValueNotifier(null);

  static GuardBrain? _brain;
  static AiBridge? _bridge;
  static StreamSubscription<GuardState>? _states;

  static bool get isRunning => _brain != null;

  /// Starts the engine for a trip (alarms + events on) or for calibration
  /// (always calibrates; no alarms). Stops any engine already running.
  static Future<void> start({required bool calibration}) async {
    await stop();
    final brain = GuardBrain(_source(calibration),
        driverId: ApiService.currentUser?.id ?? 'guest');
    _brain = brain;
    _states = brain.states.listen((s) => state.value = s);
    if (!calibration) _bridge = AiBridge(brain)..attach();
    await brain.start(mode: calibration ? GuardMode.calibration : GuardMode.monitoring);
  }

  /// Stops the engine and the alarm. The events so far are already in the trip.
  static Future<void> stop() async {
    final brain = _brain, bridge = _bridge, states = _states;
    _brain = null;
    _bridge = null;
    _states = null;
    await bridge?.detach();
    await states?.cancel();
    await brain?.dispose();
    state.value = null;
  }

  /// Completes when the calibrated profile is saved on the phone.
  static Future<void> get profileSaved => _brain?.profileSaved ?? Future.value();

  static FrameSource _source(bool calibration) {
    if (calibration) return FakeFrameSource(FakeScenario.calibration);
    final scenario = FakeScenario.all.firstWhere((s) => s.name == _scenarioName,
        orElse: () => FakeScenario.shortTrip);
    return FakeFrameSource(scenario, loop: true);
  }
}
