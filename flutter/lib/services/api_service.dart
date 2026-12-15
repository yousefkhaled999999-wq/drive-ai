import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../l10n/tr.dart';

/// Error coming back from the backend.
/// The backend sends `{ "error": { "code", "message", "field" } }`.
class ApiException implements Exception {
  ApiException(this.message, {this.code, this.field, this.statusCode});

  final String message;
  final String? code;
  final String? field;
  final int? statusCode;

  @override
  String toString() => message;
}

/// The signed-in driver, from `GET /me` (or the `user` in the login reply).
class AppUser {
  AppUser({
    required this.id,
    required this.name,
    required this.email,
    this.companyName,
    this.shift,
    this.consentGiven = false,
    this.hasFaceProfile = false,
  });

  final String id;
  final String name;
  final String email;
  final String? companyName;
  final String? shift;
  final bool consentGiven;
  final bool hasFaceProfile;

  String get firstName {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.isEmpty ? name : parts.first;
  }

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final value = parts.take(2).map((p) => p[0].toUpperCase()).join();
    return value.isEmpty ? '?' : value;
  }

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
        id: '${json['id'] ?? ''}',
        name: (json['name'] ?? '').toString(),
        email: (json['email'] ?? '').toString(),
        companyName: json['companyName']?.toString(),
        shift: json['shift']?.toString(),
        consentGiven: json['consentGiven'] == true,
        hasFaceProfile: json['hasFaceProfile'] == true,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        if (companyName != null) 'companyName': companyName,
        if (shift != null) 'shift': shift,
        'consentGiven': consentGiven,
        'hasFaceProfile': hasFaceProfile,
      };
}

/// Risk level of a trip, as the backend names it (0-39 LOW, 40-69 MEDIUM,
/// 70-100 HIGH).
enum RiskLevel { low, medium, high }

/// One trip from `GET /trips`.
///
/// The field names aren't pinned down yet: the backend plan says
/// `riskValue` / `drowsyCount` / `phoneCount`, while the dashboard reads
/// `riskScore` / `drowsinessEvents` / `phoneUseEvents`. Both are accepted
/// (the dashboard reads them the same tolerant way).
class Trip {
  Trip({
    required this.id,
    required this.status,
    this.startTime,
    this.endTime,
    this.distanceKm,
    this.riskValue,
    this.riskLevel,
    this.drowsyCount = 0,
    this.phoneCount = 0,
    this.uploadStatus,
    this.serverTripId,
  });

  final String id;

  /// IN_PROGRESS, ENDED (or COMPLETED on older rows).
  final String status;
  final DateTime? startTime; // local time
  final DateTime? endTime; // local time
  final double? distanceKm;
  final int? riskValue;
  final RiskLevel? riskLevel;
  final int drowsyCount;
  final int phoneCount;
  /// Local-only sync state: PENDING / UPLOADED / null (unknown/remote).
  final String? uploadStatus;
  /// Server trip id once uploaded (may equal id for remote trips).
  final String? serverTripId;

  bool get inProgress => status.toUpperCase() == 'IN_PROGRESS';
  int get alerts => drowsyCount + phoneCount;

  Duration? get duration {
    if (startTime == null || endTime == null) return null;
    final d = endTime!.difference(startTime!);
    return d.isNegative ? null : d;
  }

  static dynamic _pick(Map json, List<String> keys) {
    for (final k in keys) {
      if (json[k] != null) return json[k];
    }
    return null;
  }

  static DateTime? _date(dynamic v) =>
      v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

  static num? _num(dynamic v) => v is num ? v : num.tryParse('${v ?? ''}');

  static RiskLevel? levelFrom(dynamic level, int? value) {
    switch (level?.toString().toUpperCase()) {
      case 'LOW':
        return RiskLevel.low;
      case 'MEDIUM':
        return RiskLevel.medium;
      case 'HIGH':
        return RiskLevel.high;
    }
    if (value == null) return null;
    if (value < 40) return RiskLevel.low;
    if (value < 70) return RiskLevel.medium;
    return RiskLevel.high;
  }

  factory Trip.fromJson(Map json) {
    final value = _num(_pick(json, ['riskValue', 'riskScore', 'score']))?.round();
    return Trip(
      id: '${_pick(json, ['id', 'tripId', 'clientTripId']) ?? ''}',
      status: (_pick(json, ['status', 'state']) ?? 'ENDED').toString(),
      startTime: _date(_pick(json, ['startTime', 'startedAt', 'start_time'])),
      endTime: _date(_pick(json, ['endTime', 'endedAt', 'end_time'])),
      distanceKm: _num(_pick(json, ['distanceKm', 'distance_km']))?.toDouble(),
      riskValue: value,
      riskLevel: levelFrom(_pick(json, ['riskLevel', 'level']), value),
      drowsyCount: _num(_pick(json, [
            'drowsyCount',
            'drowsinessEvents',
            'drowsyEvents',
            'drowsinessCount',
          ]))?.toInt() ??
          0,
      phoneCount: _num(_pick(json, [
            'phoneCount',
            'phoneUseEvents',
            'phoneEvents',
            'phoneUseCount',
          ]))?.toInt() ??
          0,
      uploadStatus: _pick(json, ['uploadStatus', 'upload_status'])?.toString(),
      serverTripId: _pick(json, ['serverTripId', 'server_trip_id'])?.toString(),
    );
  }
}

/// One alert inside a trip, from `GET /trips/{id}/events`.
/// type: EYE_CLOSURE, YAWN, HEAD_NOD or PHONE_USE.
class TripEvent {
  TripEvent({required this.type, this.time, this.durationSec, this.severity});

  final String type;
  final DateTime? time; // local time
  final double? durationSec;
  final RiskLevel? severity;

  bool get isPhone => type == 'PHONE_USE';

  factory TripEvent.fromJson(Map json) {
    final type = (Trip._pick(json, ['type', 'eventType', 'category']) ?? 'EVENT')
        .toString()
        .toUpperCase();
    return TripEvent(
      type: type,
      time: Trip._date(Trip._pick(json, ['startTime', 'time', 'timestamp', 'createdAt'])),
      durationSec:
          Trip._num(Trip._pick(json, ['durationSec', 'durationSeconds', 'duration']))?.toDouble(),
      severity: Trip.levelFrom(Trip._pick(json, ['severity', 'level']), null),
    );
  }

  /// A list reply, or `{ "events": [...] }` (or `rows`).
  static List<TripEvent> listFrom(dynamic data) {
    final list = data is List
        ? data
        : data is Map
            ? (data['events'] ?? data['rows'] ?? data['items'])
            : null;
    if (list is! List) return [];
    final events = list
        .whereType<Map>()
        .map((e) => TripEvent.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    events.sort((a, b) => (a.time ?? epoch).compareTo(b.time ?? epoch));
    return events;
  }
}

/// What the splash found when it checked the saved sign-in.
enum SessionStatus {
  /// No saved token: the driver has to sign in.
  signedOut,

  /// The server refused the saved token. It has been removed.
  expired,

  /// The server accepted the token; [ApiService.currentUser] is fresh.
  online,

  /// The token couldn't be checked (no internet, server down). The driver
  /// stays signed in, with the profile saved at the last sign-in.
  offline,
}

/// One place for every backend call: the base URL, the 3 required headers,
/// the token, and reading errors from `error.message`.
class ApiService {
  static const String baseUrl =
      'https://driveguard-backend-production-0faaafc1.up.railway.app';

  /// English; pass it through `tr` to show it.
  static const String sessionExpiredMessage =
      'Your session expired. Please sign in again.';

  static const Duration _timeout = Duration(seconds: 30);
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _tokenKey = 'token';
  static const String _userKey = 'user';

  /// Sends every request. Tests put a fake client here.
  static http.Client client = http.Client();

  /// The signed-in driver. Screens read the name from here. After an offline
  /// start this is the profile saved at the last sign-in (or null).
  static AppUser? currentUser;

  /// True once the server has accepted the token in this run of the app.
  static bool sessionVerified = false;

  /// Runs when the server refuses the token during normal use; the driver
  /// is already signed out by then. Return false if the app can't leave the
  /// current screen yet (a trip is running): the next server call asks again.
  static bool Function()? onSessionExpired;

  static bool _expiring = false;
  static bool _expiryPending = false;

  static Future<String?> readToken() => _storage.read(key: _tokenKey);

  static Map<String, String> _headers(String? token) => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'X-Client': 'mobile',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  /// [handleExpiry]: a 401 on a signed-in call signs the driver out and
  /// calls [onSessionExpired]. Only the splash check turns it off.
  static Future<dynamic> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
    bool handleExpiry = true,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final saved = auth ? await readToken() : null;
    final token = (saved == null || saved.isEmpty) ? null : saved;
    if (auth && token == null) {
      // Signed out already: don't ask the server.
      if (handleExpiry && _expiryPending) _announceExpiry();
      throw ApiException(tr(sessionExpiredMessage), statusCode: 401);
    }
    final headers = _headers(token);
    http.Response response;
    try {
      if (method == 'POST') {
        response = await client
            .post(uri, headers: headers, body: jsonEncode(body ?? {}))
            .timeout(_timeout);
      } else if (method == 'PATCH') {
        response = await client
            .patch(uri, headers: headers, body: jsonEncode(body ?? {}))
            .timeout(_timeout);
      } else {
        response = await client.get(uri, headers: headers).timeout(_timeout);
      }
    } on TimeoutException {
      throw ApiException(tr('The server took too long to answer. Try again.'));
    } on SocketException {
      throw ApiException(tr('No internet connection.'));
    } on http.ClientException {
      throw ApiException(tr('Could not connect to the server.'));
    } on IOException {
      // For example a TLS failure on a Wi-Fi with a sign-in page.
      throw ApiException(tr('Could not connect to the server.'));
    }

    if (response.statusCode == 401 && token != null) {
      if (handleExpiry) await _expire(token);
      throw ApiException(tr(sessionExpiredMessage), statusCode: 401);
    }

    dynamic data;
    if (response.body.isNotEmpty) {
      try {
        data = jsonDecode(response.body);
      } catch (_) {
        data = null;
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return data;
    }

    final error = data is Map ? data['error'] : null;
    if (error is Map) {
      throw ApiException(
        (error['message'] ?? 'Something went wrong.').toString(),
        code: error['code']?.toString(),
        field: error['field']?.toString(),
        statusCode: response.statusCode,
      );
    }
    throw ApiException(
      tr('Something went wrong ({code}).', {'code': response.statusCode}),
      statusCode: response.statusCode,
    );
  }

  /// Signs out after the server refused [usedToken]. Runs once when several
  /// calls fail together, and does nothing if the driver signed in again
  /// while the call was out.
  static Future<void> _expire(String usedToken) async {
    if (_expiring) return;
    _expiring = true;
    try {
      if (await readToken() != usedToken) return;
      await logout();
      _announceExpiry();
    } finally {
      _expiring = false;
    }
  }

  static void _announceExpiry() {
    _expiryPending = !(onSessionExpired?.call() ?? true);
  }

  /// Keeps [user] as the signed-in driver and saves a copy for offline starts.
  static Future<AppUser> _setUser(AppUser user) async {
    currentUser = user;
    sessionVerified = true;
    try {
      await _storage.write(key: _userKey, value: jsonEncode(user.toJson()));
    } catch (_) {
      // Only offline starts read the copy; never fail a sign-in over it.
    }
    return user;
  }

  static Future<AppUser?> _savedUser() async {
    try {
      final raw = await _storage.read(key: _userKey);
      final json = raw == null ? null : jsonDecode(raw);
      return json is Map ? AppUser.fromJson(Map<String, dynamic>.from(json)) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<AppUser> _saveSession(dynamic data) async {
    final token = data is Map ? data['token'] : null;
    if (token == null) {
      throw ApiException(tr('Server did not return a login token.'));
    }
    await _storage.write(key: _tokenKey, value: token.toString());
    _expiryPending = false;
    final user = data['user'];
    if (user is Map) {
      return _setUser(AppUser.fromJson(Map<String, dynamic>.from(user)));
    }
    // The sign-in screen shows its own errors.
    return loadMe(handleExpiry: false);
  }

  /// `POST /auth/login`.
  static Future<AppUser> login({
    required String email,
    required String password,
  }) async {
    final data = await _send(
      'POST',
      '/auth/login',
      auth: false,
      body: {'email': email.trim(), 'password': password},
    );
    return _saveSession(data);
  }

  /// `POST /auth/register` (private driver, no company). Signs the driver in.
  static Future<AppUser> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final data = await _send(
      'POST',
      '/auth/register',
      auth: false,
      body: {'name': name.trim(), 'email': email.trim(), 'password': password},
    );
    return _saveSession(data);
  }

  /// `POST /auth/accept-invite`: joins the company that invited this driver
  /// from the dashboard. [code] is the invite code, for example `4ZC8-V2`.
  /// The driver's name is already on the invite, so it is not sent.
  static Future<AppUser> acceptInvite({
    required String code,
    required String email,
    required String password,
  }) async {
    final data = await _send(
      'POST',
      '/auth/accept-invite',
      auth: false,
      body: {
        'code': code.trim(),
        'email': email.trim(),
        'password': password,
      },
    );
    return _saveSession(data);
  }

  /// `POST /auth/forgot-password`. The backend answers 200 for any email.
  static Future<void> forgotPassword(String email) async {
    await _send(
      'POST',
      '/auth/forgot-password',
      auth: false,
      body: {'email': email.trim()},
    );
  }

  /// `GET /me`.
  static Future<AppUser> loadMe({bool handleExpiry = true}) async {
    final data = await _send('GET', '/me', handleExpiry: handleExpiry);
    if (data is! Map) throw ApiException(tr('Unexpected reply from the server.'));
    return _setUser(AppUser.fromJson(Map<String, dynamic>.from(data)));
  }

  /// `GET /trips`: the driver's own trips, newest first.
  /// The reply may be a list or `{ "trips": [...] }` (or `rows` / `items`).
  static Future<List<Trip>> getTrips() async {
    final data = await _send('GET', '/trips');
    final list = data is List
        ? data
        : data is Map
            ? (data['trips'] ?? data['rows'] ?? data['items'] ?? data['data'])
            : null;
    if (list is! List) throw ApiException(tr('Unexpected reply from the server.'));
    final trips = list
        .whereType<Map>()
        .map((e) => Trip.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    trips.sort((a, b) => (b.startTime ?? epoch).compareTo(a.startTime ?? epoch));
    return trips;
  }

  /// `GET /trips/{id}`. The reply may be the trip or `{ "trip": {...} }`.
  static Future<Trip> getTrip(String id) async {
    final data = await _send('GET', '/trips/${Uri.encodeComponent(id)}');
    final map = data is Map && data['trip'] is Map ? data['trip'] : data;
    if (map is! Map) throw ApiException(tr('Unexpected reply from the server.'));
    return Trip.fromJson(map);
  }


  static Map<String, dynamic> _tripBody(Trip trip) => {
        'clientTripId': trip.id,
        'status': trip.status,
        'startTime': trip.startTime?.toUtc().toIso8601String(),
        'endTime': trip.endTime?.toUtc().toIso8601String(),
        'distanceKm': trip.distanceKm,
        'riskValue': trip.riskValue,
        'riskLevel': switch (trip.riskLevel) {
          RiskLevel.low => 'LOW',
          RiskLevel.medium => 'MEDIUM',
          RiskLevel.high => 'HIGH',
          null => null,
        },
        'drowsyCount': trip.drowsyCount,
        'phoneCount': trip.phoneCount,
      };

  /// Alias to match PDF/backend naming.
  static Future<Trip> uploadTrip(Trip trip, {List<TripEvent> events = const []}) =>
      createTrip(trip, events: events);

  /// `POST /trips`: create/update the current trip on the server.
  static Future<Trip> createTrip(Trip trip, {List<TripEvent> events = const []}) async {
    final data = await _send(
      'POST',
      '/trips',
      body: {
        ..._tripBody(trip),
        'events': events
            .map((e) => {
                  'type': e.type,
                  'startTime': e.time?.toUtc().toIso8601String(),
                  'durationSec': e.durationSec,
                  'severity': switch (e.severity) {
                    RiskLevel.low => 'LOW',
                    RiskLevel.medium => 'MEDIUM',
                    RiskLevel.high => 'HIGH',
                    null => null,
                  },
                })
            .toList(),
      },
    );
    final map = data is Map && data['trip'] is Map ? data['trip'] : data;
    if (map is! Map) throw ApiException(tr('Unexpected reply from the server.'));
    return Trip.fromJson(Map<String, dynamic>.from(map));
  }

  /// `PATCH /trips/{id}`: update an existing trip.
  static Future<Trip> updateTrip(String id, Map<String, dynamic> patch) async {
    final data = await _send('PATCH', '/trips/${Uri.encodeComponent(id)}', body: patch);
    final map = data is Map && data['trip'] is Map ? data['trip'] : data;
    if (map is! Map) throw ApiException(tr('Unexpected reply from the server.'));
    return Trip.fromJson(Map<String, dynamic>.from(map));
  }

  /// `POST /trips/{id}/events`: add alert events for a trip.
  static Future<void> addTripEvents(String id, List<TripEvent> events) async {
    if (events.isEmpty) return;
    await _send(
      'POST',
      '/trips/${Uri.encodeComponent(id)}/events',
      body: {
        'events': events
            .map((e) => {
                  'type': e.type,
                  'startTime': e.time?.toUtc().toIso8601String(),
                  'durationSec': e.durationSec,
                  'severity': switch (e.severity) {
                    RiskLevel.low => 'LOW',
                    RiskLevel.medium => 'MEDIUM',
                    RiskLevel.high => 'HIGH',
                    null => null,
                  },
                })
            .toList(),
      },
    );
  }
  /// `GET /trips/{id}/events`, oldest first.
  static Future<List<TripEvent>> getTripEvents(String id) async {
    final data = await _send('GET', '/trips/${Uri.encodeComponent(id)}/events');
    return TripEvent.listFrom(data);
  }

  /// Splash check of the saved sign-in. Never throws: the splash waits on it.
  static Future<SessionStatus> restoreSession() async {
    try {
      final token = await readToken();
      if (token == null || token.isEmpty) return SessionStatus.signedOut;
    } catch (_) {
      return SessionStatus.signedOut; // storage unreadable: sign in again
    }
    try {
      await loadMe(handleExpiry: false);
      return SessionStatus.online;
    } on ApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        try {
          await logout();
        } catch (_) {}
        return SessionStatus.expired;
      }
    } catch (_) {
      // Anything else unexpected: same as no internet.
    }
    currentUser ??= await _savedUser();
    return SessionStatus.offline;
  }

  static Future<void> logout() async {
    currentUser = null;
    sessionVerified = false;
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _userKey);
  }
}