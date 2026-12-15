// Connects the AI engine (GuardBrain, packages/ai_engine) to what the app
// already has. The engine only says "alarm now" and "this episode ended";
// this file does the rest:
//   * shouldBeep -> AlarmSound (loops by itself) + vibration every 1.5 s,
//     on its own, without a button. Stops when shouldBeep is false again.
//   * every GuardEvent -> TripTimerController.recordEvent (the same list the
//     trip summary and the history read).
//   * after every event -> the running trip is saved as a draft
//     (status ACTIVE) with LocalTripStore.saveTrip, so the events are not lost
//     if the app is closed in the middle of the trip.
//
// Plan: docs/ON_DEVICE_ENGINE.md part 8. Owner of the AI side: person 2;
// this file is in lib/, so the Flutter team reviews it.
import 'dart:async';

import 'package:ai_engine/ai_engine.dart';
import 'package:flutter/services.dart';

import '../screens/trip_and_monitoring_flow.dart' show TripTimerController;
import 'alarm_sound.dart';
import 'api_service.dart';
import 'local_prefs.dart';

class AiBridge {
  /// The defaults are the real app services; tests pass fakes.
  AiBridge(
    this.brain, {
    Future<void> Function(AlarmKind kind) playAlarm = AlarmSound.play,
    Future<void> Function() stopAlarm = AlarmSound.stop,
    void Function(AlarmKind kind) vibrate = vibrateFor,
    void Function(GuardEvent event) recordEvent = recordInTrip,
    Future<void> Function() saveDraft = saveTripDraft,
    this.vibrateEvery = const Duration(milliseconds: 1500),
  })  : _playAlarm = playAlarm,
        _stopAlarm = stopAlarm,
        _vibrate = vibrate,
        _recordEvent = recordEvent,
        _saveDraft = saveDraft;

  final GuardBrain brain;
  final Duration vibrateEvery;
  final Future<void> Function(AlarmKind) _playAlarm;
  final Future<void> Function() _stopAlarm;
  final void Function(AlarmKind) _vibrate;
  final void Function(GuardEvent) _recordEvent;
  final Future<void> Function() _saveDraft;

  StreamSubscription<GuardState>? _states;
  StreamSubscription<GuardEvent>? _events;
  Timer? _buzz;
  Future<void> _saving = Future.value();

  /// The alarm playing now, or null.
  AlarmKind? get alarm => _alarm;
  AlarmKind? _alarm;

  /// Completes when the last draft save is done.
  Future<void> get saved => _saving;

  /// Starts listening to [brain]. Call before brain.start().
  void attach() {
    _states ??= brain.states.listen(_onState);
    _events ??= brain.events.listen(_onEvent);
  }

  /// Stops listening and silences the alarm.
  Future<void> detach() async {
    await _states?.cancel();
    await _events?.cancel();
    _states = null;
    _events = null;
    await _setAlarm(null);
    await _saving;
  }

  void _onState(GuardState s) {
    final want = !s.shouldBeep
        ? null
        : s.level == GuardLevel.phone
            ? AlarmKind.phone
            : AlarmKind.drowsy;
    if (want != _alarm) unawaited(_setAlarm(want));
  }

  Future<void> _setAlarm(AlarmKind? kind) async {
    if (kind == _alarm) return;
    _alarm = kind;
    _buzz?.cancel();
    _buzz = null;
    if (kind == null) {
      await _stopAlarm();
      return;
    }
    _vibrate(kind);
    _buzz = Timer.periodic(vibrateEvery, (_) => _vibrate(kind));
    await _playAlarm(kind);
  }

  void _onEvent(GuardEvent e) {
    _recordEvent(e);
    // One save after another, so an older draft never overwrites a newer one.
    _saving = _saving.then((_) => _saveDraft()).catchError((Object _) {});
  }

  /// How serious each event is for the trip summary.
  static RiskLevel severityOf(GuardEventType type) => switch (type) {
        GuardEventType.eyeClosure || GuardEventType.headNod => RiskLevel.high,
        GuardEventType.phoneUse => RiskLevel.medium,
        GuardEventType.yawn => RiskLevel.low,
      };

  /// Adds [e] to the running trip, with the time the episode STARTED.
  static void recordInTrip(GuardEvent e) => TripTimerController.recordEvent(
        type: e.type.apiName,
        durationSec: e.durationSec,
        severity: severityOf(e.type),
        time: e.startTime,
      );

  /// Saves the running trip and its events so far (status ACTIVE). The final
  /// save at the end of the trip uses the same id and replaces it.
  static Future<void> saveTripDraft() async {
    final id = TripTimerController.tripId;
    if (id == null) return; // no trip running
    final events = List<TripEvent>.from(TripTimerController.events);
    await LocalTripStore.saveTrip(
      Trip(
        id: id,
        status: 'ACTIVE',
        startTime: TripTimerController.startedAt,
        distanceKm: TripTimerController.distanceKm.value,
        drowsyCount: TripTimerController.drowsyAlertsCount,
        phoneCount: TripTimerController.phoneAlertsCount,
      ),
      events: events,
    );
  }
}

/// Strong buzz for drowsiness, softer for the phone (same as _FullScreenAlert).
void vibrateFor(AlarmKind kind) {
  if (kind == AlarmKind.drowsy) {
    HapticFeedback.heavyImpact();
  } else {
    HapticFeedback.mediumImpact();
  }
}
