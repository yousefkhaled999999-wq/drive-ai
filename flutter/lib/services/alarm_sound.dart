import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which alarm to play: drowsiness is urgent, phone use is calmer.
enum AlarmKind { drowsy, phone }

/// The in-trip alarm sound and its saved volume.
///
/// The volume never goes below 60% (Settings slider range), so a driver
/// cannot turn the alarm into silence. On Android the sound plays on the
/// alarm stream and on iOS it ignores the silent switch, so it is heard
/// even when the phone is on silent.
class AlarmSound {
  AlarmSound._();

  static const double minVolume = 0.6;
  static const double maxVolume = 1.0;
  static const double defaultVolume = 0.85;
  static const String _volumeKey = 'alert_volume';

  /// The saved alarm volume (0.6 – 1.0).
  static final ValueNotifier<double> volume = ValueNotifier(defaultVolume);

  static AudioPlayer? _player;
  static AlarmKind? _playing;

  static String _asset(AlarmKind kind) => switch (kind) {
        AlarmKind.drowsy => 'sounds/alarm_drowsy.wav',
        AlarmKind.phone => 'sounds/alarm_phone.wav',
      };

  static double _clamp(double v) => v.clamp(minVolume, maxVolume).toDouble();

  /// Reads the saved volume. Errors are ignored (default stays).
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getDouble(_volumeKey);
      if (saved != null) volume.value = _clamp(saved);
    } catch (_) {}
  }

  /// Changes the volume now (also on a playing alarm) and saves it.
  static Future<void> setVolume(double v) async {
    volume.value = _clamp(v);
    unawaited(_player?.setVolume(volume.value).catchError((_) {}));
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_volumeKey, volume.value);
    } catch (_) {}
  }

  static AudioPlayer _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final p = AudioPlayer(playerId: 'drive_guard_alarm');
    // Best effort: some platforms (desktop, web) ignore the audio context.
    unawaited(p
        .setAudioContext(AudioContext(
          android: const AudioContextAndroid(
            usageType: AndroidUsageType.alarm,
            contentType: AndroidContentType.sonification,
            audioFocus: AndroidAudioFocus.gainTransientMayDuck,
            stayAwake: true,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: const {AVAudioSessionOptions.duckOthers},
          ),
        ))
        .catchError((_) {}));
    _player = p;
    return p;
  }

  /// Plays the alarm on a loop until [stop]. Never throws: a sound
  /// failure must not break the alert screen (vibration still runs).
  static Future<void> play(AlarmKind kind) async {
    if (_playing == kind) return;
    _playing = kind;
    try {
      final p = _ensurePlayer();
      await p.stop();
      await p.setReleaseMode(ReleaseMode.loop);
      await p.play(AssetSource(_asset(kind)), volume: volume.value);
      // Stopped while it was starting.
      if (_playing != kind) await p.stop();
    } catch (e) {
      debugPrint('Alarm sound failed: $e');
    }
  }

  /// Plays the alarm once at the current volume (Settings preview).
  static Future<void> preview() async {
    _playing = null;
    try {
      final p = _ensurePlayer();
      await p.stop();
      await p.setReleaseMode(ReleaseMode.stop);
      await p.play(AssetSource(_asset(AlarmKind.drowsy)), volume: volume.value);
    } catch (e) {
      debugPrint('Alarm preview failed: $e');
    }
  }

  /// Stops any alarm or preview.
  static Future<void> stop() async {
    _playing = null;
    try {
      await _player?.stop();
    } catch (_) {}
  }
}
