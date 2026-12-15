import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'api_service.dart';

/// Small things the app keeps on the phone.
class LocalPrefs {
  static const _calibratedPrefix = 'face_calibrated_';
  static const _guestCalibratedKey = 'face_calibrated_guest';

  static String? _resolveUserId(String? userId) {
    final explicit = userId?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;

    final currentId = ApiService.currentUser?.id.trim();
    if (currentId != null && currentId.isNotEmpty) return currentId;

    return null;
  }

  static String _keyForUser([String? userId]) {
    final resolvedId = _resolveUserId(userId);
    if (resolvedId == null) return _guestCalibratedKey;
    return '$_calibratedPrefix${Uri.encodeComponent(resolvedId)}';
  }

  /// Whether the given driver (or the currently signed-in driver) has
  /// completed calibration on this phone.
  static Future<bool> isCalibrated({String? userId}) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyForUser(userId)) ?? false;
  }

  /// Marks calibration state for the given driver (or the currently signed-in
  /// driver) on this phone.
  static Future<void> setCalibrated(bool value, {String? userId}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyForUser(userId), value);
  }
}

/// Local storage for completed/recorded trips and their alert events,
/// isolated per driver account (`AppUser.id`).
class LocalTripStore {
  static const _tripsPrefix = 'local_trips_v2_';
  static const _eventsPrefix = 'local_trip_events_v2_';
  static const _deletedIdsPrefix = 'local_deleted_trip_ids_v2_';
  static const _guestScope = 'guest';

  static String _userScope([String? userId]) {
    final explicit = userId?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return Uri.encodeComponent(explicit);
    }

    final currentId = ApiService.currentUser?.id.trim();
    if (currentId != null && currentId.isNotEmpty) {
      return Uri.encodeComponent(currentId);
    }

    return _guestScope;
  }

  static String _tripsKey([String? userId]) => '$_tripsPrefix${_userScope(userId)}';

  static String _eventsKey(String tripId, {String? userId}) =>
      '$_eventsPrefix${_userScope(userId)}_${Uri.encodeComponent(tripId)}';

  static String _deletedIdsKey([String? userId]) =>
      '$_deletedIdsPrefix${_userScope(userId)}';

  static String _riskLevelToString(RiskLevel? level) {
    switch (level) {
      case RiskLevel.low:
        return 'LOW';
      case RiskLevel.medium:
        return 'MEDIUM';
      case RiskLevel.high:
        return 'HIGH';
      case null:
        return 'LOW';
    }
  }

  static Map<String, dynamic> _tripToJson(Trip trip) => {
        'id': trip.id,
        'status': trip.status,
        'startTime': trip.startTime?.toIso8601String(),
        'endTime': trip.endTime?.toIso8601String(),
        'distanceKm': trip.distanceKm,
        'riskValue': trip.riskValue,
        'riskLevel':
            trip.riskLevel == null ? null : _riskLevelToString(trip.riskLevel),
        'drowsyCount': trip.drowsyCount,
        'phoneCount': trip.phoneCount,
      };

  static Map<String, dynamic> _eventToJson(TripEvent event) => {
        'type': event.type,
        'time': event.time?.toIso8601String(),
        'durationSec': event.durationSec,
        'severity':
            event.severity == null ? null : _riskLevelToString(event.severity),
      };

  static Future<Set<String>> getDeletedTripIds({String? userId}) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_deletedIdsKey(userId)) ?? const [];
    return list.where((id) => id.trim().isNotEmpty).toSet();
  }

  static Future<List<Trip>> getTrips({String? userId}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_tripsKey(userId));
    if (raw == null || raw.isEmpty) return [];

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final trips = decoded
          .whereType<Map>()
          .map((item) => Trip.fromJson(Map<String, dynamic>.from(item)))
          .toList();
      final epoch = DateTime.fromMillisecondsSinceEpoch(0);
      trips.sort(
          (a, b) => (b.startTime ?? epoch).compareTo(a.startTime ?? epoch));
      return trips;
    } catch (_) {
      return [];
    }
  }

  static Future<List<TripEvent>> getTripEvents(
    String tripId, {
    String? userId,
  }) async {
    if (tripId.isEmpty) return [];
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_eventsKey(tripId, userId: userId));
    if (raw == null || raw.isEmpty) return [];

    try {
      final decoded = jsonDecode(raw);
      return TripEvent.listFrom(decoded);
    } catch (_) {
      return [];
    }
  }

  /// Saves or updates a trip locally for the current driver and stores its alert events.
  static Future<Trip> saveTrip(
    Trip trip, {
    List<TripEvent> events = const [],
    String? userId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final id = trip.id.trim().isNotEmpty
        ? trip.id.trim()
        : 'local_${DateTime.now().millisecondsSinceEpoch}';

    final drowsyFromEvents = events.where((e) => !e.isPhone).length;
    final phoneFromEvents = events.where((e) => e.isPhone).length;

    final savedTrip = Trip(
      id: id,
      status: trip.status.isEmpty ? 'ENDED' : trip.status,
      startTime: trip.startTime,
      endTime: trip.endTime,
      distanceKm: trip.distanceKm,
      riskValue: trip.riskValue,
      riskLevel: trip.riskLevel,
      drowsyCount: trip.drowsyCount > 0 ? trip.drowsyCount : drowsyFromEvents,
      phoneCount: trip.phoneCount > 0 ? trip.phoneCount : phoneFromEvents,
    );

    final deletedIds = await getDeletedTripIds(userId: userId);
    if (deletedIds.remove(id)) {
      await prefs.setStringList(_deletedIdsKey(userId), deletedIds.toList());
    }

    final existing = await getTrips(userId: userId);
    final updated = <Trip>[
      savedTrip,
      ...existing.where((t) => t.id != id),
    ];

    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    updated.sort(
        (a, b) => (b.startTime ?? epoch).compareTo(a.startTime ?? epoch));

    await prefs.setString(
      _tripsKey(userId),
      jsonEncode(updated.map(_tripToJson).toList()),
    );

    final sortedEvents = [...events];
    sortedEvents.sort(
      (a, b) => (a.time ?? epoch).compareTo(b.time ?? epoch),
    );
    await prefs.setString(
      _eventsKey(id, userId: userId),
      jsonEncode(sortedEvents.map(_eventToJson).toList()),
    );

    return savedTrip;
  }

  /// Clears local trips/events for the current driver and records any known trip IDs
  /// as cleared locally so deleted items don't immediately pop back up.
  static Future<void> clearTrips({
    String? userId,
    Iterable<String> extraTripIdsToHide = const [],
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final trips = await getTrips(userId: userId);
    final idsToHide = <String>{
      ...extraTripIdsToHide.where((id) => id.trim().isNotEmpty),
      ...trips.map((t) => t.id).where((id) => id.trim().isNotEmpty),
    };

    for (final id in idsToHide) {
      await prefs.remove(_eventsKey(id, userId: userId));
    }
    await prefs.remove(_tripsKey(userId));

    final existingDeleted = await getDeletedTripIds(userId: userId);
    existingDeleted.addAll(idsToHide);
    await prefs.setStringList(
      _deletedIdsKey(userId),
      existingDeleted.toList(),
    );
  }
}