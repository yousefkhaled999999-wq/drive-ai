// The driver's calibration, saved once (at registration) and loaded on every
// drive. Same JSON as Python's profiles/<driver_id>.json, stored in
// shared_preferences under 'driver_profile_<userId>'.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

@immutable
class DriverProfile {
  const DriverProfile({
    required this.earThreshold,
    required this.baselineEar,
    required this.baselinePitch,
    required this.baselineRoll,
    this.driverId,
    this.calibratedAt,
  });

  final double earThreshold;
  final double baselineEar;
  final double baselinePitch;
  final double baselineRoll;
  final String? driverId;

  /// Local time, whole seconds, like Python's isoformat(timespec="seconds").
  final String? calibratedAt;

  /// Python load_profile: null when a value is missing or not a number.
  static DriverProfile? fromJson(Object? json) {
    if (json is! Map) return null;
    double? num_(Object? v) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v);
      return null;
    }

    final ear = num_(json['ear_threshold']);
    final base = num_(json['baseline_ear']);
    final pitch = num_(json['baseline_pitch']);
    final roll = num_(json['baseline_roll']);
    if (ear == null || base == null || pitch == null || roll == null) return null;
    return DriverProfile(
      earThreshold: ear,
      baselineEar: base,
      baselinePitch: pitch,
      baselineRoll: roll,
      driverId: json['driver_id']?.toString(),
      calibratedAt: json['calibrated_at']?.toString(),
    );
  }

  Map<String, Object?> toJson() => {
        'ear_threshold': earThreshold,
        'baseline_ear': baselineEar,
        'baseline_pitch': baselinePitch,
        'baseline_roll': baselineRoll,
        if (driverId != null) 'driver_id': driverId,
        if (calibratedAt != null) 'calibrated_at': calibratedAt,
      };

  DriverProfile copyWith({String? driverId, String? calibratedAt}) => DriverProfile(
        earThreshold: earThreshold,
        baselineEar: baselineEar,
        baselinePitch: baselinePitch,
        baselineRoll: baselineRoll,
        driverId: driverId ?? this.driverId,
        calibratedAt: calibratedAt ?? this.calibratedAt,
      );

  @override
  bool operator ==(Object other) =>
      other is DriverProfile &&
      other.earThreshold == earThreshold &&
      other.baselineEar == baselineEar &&
      other.baselinePitch == baselinePitch &&
      other.baselineRoll == baselineRoll &&
      other.driverId == driverId &&
      other.calibratedAt == calibratedAt;

  @override
  int get hashCode => Object.hash(
      earThreshold, baselineEar, baselinePitch, baselineRoll, driverId, calibratedAt);
}

/// Saves and loads profiles on the phone (Python save_profile / load_profile).
class DriverProfileStore {
  const DriverProfileStore();

  static String keyFor(String userId) => 'driver_profile_$userId';

  /// The saved profile, or null if this driver was never calibrated (or the
  /// saved value is broken: then he simply calibrates again).
  Future<DriverProfile?> load(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(keyFor(userId));
    if (raw == null) return null;
    try {
      return DriverProfile.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  /// Saves [profile] with driver_id and calibrated_at (now). Returns what was saved.
  Future<DriverProfile> save(String userId, DriverProfile profile,
      {DateTime? now}) async {
    final saved = profile.copyWith(
      driverId: userId,
      calibratedAt: _isoSeconds(now ?? DateTime.now()),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(keyFor(userId), jsonEncode(saved.toJson()));
    return saved;
  }

  Future<void> delete(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(keyFor(userId));
  }

  static String _isoSeconds(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}'
        'T${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }
}
