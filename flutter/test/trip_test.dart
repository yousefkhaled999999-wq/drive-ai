import 'package:drive_guard_ai/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a non-object item in the events list is skipped, not a crash', () {
    final events = TripEvent.listFrom([
      {'type': 'PHONE_USE', 'time': '2026-12-10T08:10:00Z'},
      'junk',
      null,
      {'type': 'EYE_CLOSURE', 'time': '2026-12-10T08:05:00Z'},
    ]);
    expect(events.length, 2);
    expect(events.first.type, 'EYE_CLOSURE');
  });

  test('reads the backend-plan field names', () {
    final t = Trip.fromJson({
      'id': 't1',
      'status': 'ENDED',
      'startTime': '2026-12-10T08:00:00Z',
      'endTime': '2026-12-10T08:45:00Z',
      'distanceKm': null,
      'riskValue': 80,
      'riskLevel': 'HIGH',
      'drowsyCount': 2,
      'phoneCount': 1,
    });
    expect(t.id, 't1');
    expect(t.riskValue, 80);
    expect(t.riskLevel, RiskLevel.high);
    expect(t.alerts, 3);
    expect(t.duration, const Duration(minutes: 45));
    expect(t.distanceKm, isNull);
    expect(t.inProgress, isFalse);
  });

  test('reads the dashboard field names', () {
    final t = Trip.fromJson({
      'id': 7,
      'status': 'COMPLETED',
      'startTime': '2026-12-10T08:12:00+02:00',
      'endTime': '2026-12-10T09:04:00+02:00',
      'distanceKm': 34.2,
      'riskScore': 64,
      'drowsinessEvents': 2,
      'phoneUseEvents': 1,
    });
    expect(t.id, '7');
    expect(t.riskValue, 64);
    expect(t.riskLevel, RiskLevel.medium); // worked out from the score
    expect(t.alerts, 3);
    expect(t.distanceKm, 34.2);
    expect(t.duration, const Duration(minutes: 52));
  });

  test('reads events in either shape, oldest first', () {
    final planShape = TripEvent.listFrom([
      {'type': 'PHONE_USE', 'startTime': '2026-12-10T08:30:10Z', 'durationSec': 6.1, 'severity': 'MEDIUM'},
      {'type': 'EYE_CLOSURE', 'startTime': '2026-12-10T08:12:03Z', 'durationSec': 2.4, 'severity': 'LOW'},
    ]);
    expect(planShape.map((e) => e.type), ['EYE_CLOSURE', 'PHONE_USE']);
    expect(planShape.last.isPhone, isTrue);
    expect(planShape.last.severity, RiskLevel.medium);

    final dashboardShape = TripEvent.listFrom({
      'events': [
        {'type': 'YAWN', 'time': '2026-12-10T08:47:00+02:00', 'durationSeconds': 3.2, 'severity': 'LOW'},
      ],
    });
    expect(dashboardShape.single.durationSec, 3.2);
    expect(dashboardShape.single.time, isNotNull);
    expect(TripEvent.listFrom(null), isEmpty);
  });

  test('in-progress trip without a score', () {
    final t = Trip.fromJson({'id': 'x', 'status': 'IN_PROGRESS', 'startTime': '2026-12-10T08:00:00Z'});
    expect(t.inProgress, isTrue);
    expect(t.riskValue, isNull);
    expect(t.riskLevel, isNull);
    expect(t.duration, isNull);
    expect(t.alerts, 0);
  });
}
