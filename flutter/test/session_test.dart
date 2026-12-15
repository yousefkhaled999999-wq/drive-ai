// Sign-in state: offline starts, expired tokens, and the 401 handler.
// Uses a fake HTTP client and in-memory secure storage: no real server.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drive_guard_ai/services/api_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _me = {
  'id': 'u1',
  'name': 'Sara Adel',
  'email': 'sara@example.com',
  'hasFaceProfile': true,
};

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

http.Response _refused() => _json({
      'error': {'code': 'UNAUTHORIZED', 'message': 'Invalid token'},
    }, 401);

final _is401 = isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401);

void main() {
  const storage = FlutterSecureStorage();
  late List<http.Request> sent;
  late int loginRequests; // times ApiService asked the app to show Login

  void serve(FutureOr<http.Response> Function(http.Request request) reply) {
    ApiService.client = MockClient((request) async {
      sent.add(request);
      return reply(request);
    });
  }

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.currentUser = null;
    ApiService.sessionVerified = false;
    sent = [];
    loginRequests = 0;
    ApiService.onSessionExpired = () {
      loginRequests++;
      return true;
    };
  });

  group('splash check', () {
    test('no saved token: signed out, nothing sent', () async {
      serve((_) => fail('should not call the server'));
      expect(await ApiService.restoreSession(), SessionStatus.signedOut);
      expect(sent, isEmpty);
    });

    test('token accepted: online, profile saved for offline starts', () async {
      FlutterSecureStorage.setMockInitialValues({'token': 't1'});
      serve((_) => _json(_me));

      expect(await ApiService.restoreSession(), SessionStatus.online);
      expect(sent.single.url.path, '/me');
      expect(sent.single.headers['Authorization'], 'Bearer t1');
      expect(ApiService.currentUser?.name, 'Sara Adel');
      expect(ApiService.sessionVerified, isTrue);
      expect(await storage.read(key: 'user'), contains('Sara Adel'));
    });

    for (final failure in <String, Object>{
      'no internet': const SocketException('Network is unreachable'),
      'connection dropped': http.ClientException('Connection closed'),
      'bad TLS (Wi-Fi sign-in page)': const HandshakeException('bad cert'),
      'server slow': TimeoutException('slow'),
    }.entries) {
      test('${failure.key}: offline, still signed in with saved profile',
          () async {
        FlutterSecureStorage.setMockInitialValues({
          'token': 't1',
          'user': jsonEncode(_me),
        });
        serve((_) => throw failure.value);

        expect(await ApiService.restoreSession(), SessionStatus.offline);
        expect(ApiService.currentUser?.name, 'Sara Adel');
        expect(ApiService.currentUser?.hasFaceProfile, isTrue);
        expect(ApiService.sessionVerified, isFalse);
        expect(await ApiService.readToken(), 't1');
      });
    }

    test('server error (500): offline, not signed out', () async {
      FlutterSecureStorage.setMockInitialValues({'token': 't1'});
      serve((_) => _json({'error': {'message': 'Boom'}}, 500));

      expect(await ApiService.restoreSession(), SessionStatus.offline);
      expect(ApiService.currentUser, isNull); // nothing saved yet
      expect(await ApiService.readToken(), 't1');
    });

    for (final status in [401, 403]) {
      test('token refused ($status): expired, token and profile removed',
          () async {
        FlutterSecureStorage.setMockInitialValues({
          'token': 't1',
          'user': jsonEncode(_me),
        });
        serve((_) => _json({'error': {'message': 'No'}}, status));

        expect(await ApiService.restoreSession(), SessionStatus.expired);
        expect(await ApiService.readToken(), isNull);
        expect(await storage.read(key: 'user'), isNull);
        expect(ApiService.currentUser, isNull);
        expect(loginRequests, 0, reason: 'the splash picks Login itself');
      });
    }
  });

  group('token refused during use', () {
    test('signs out and asks for Login once, even for calls in flight',
        () async {
      FlutterSecureStorage.setMockInitialValues({'token': 't1'});
      serve((_) => _refused());

      await Future.wait([
        expectLater(ApiService.getTrips(), throwsA(_is401)),
        expectLater(ApiService.loadMe(), throwsA(_is401)),
        expectLater(ApiService.getTripEvents('7'), throwsA(_is401)),
      ]);

      expect(loginRequests, 1);
      expect(await ApiService.readToken(), isNull);
      expect(ApiService.currentUser, isNull);
    });

    test('a wrong password is not an expired session', () async {
      serve((_) => _json({
            'error': {'code': 'INVALID_CREDENTIALS', 'message': 'Wrong password'},
          }, 401));

      await expectLater(
        ApiService.login(email: 'sara@example.com', password: 'nope'),
        throwsA(isA<ApiException>()
            .having((e) => e.message, 'message', 'Wrong password')),
      );
      expect(loginRequests, 0);
    });

    test('a late 401 for an old sign-in leaves the new one alone', () async {
      FlutterSecureStorage.setMockInitialValues({'token': 'old'});
      final requestSent = Completer<void>();
      final reply = Completer<http.Response>();
      serve((_) {
        requestSent.complete();
        return reply.future;
      });

      final call = ApiService.getTrips();
      await requestSent.future;
      await storage.write(key: 'token', value: 'new'); // signed in again
      reply.complete(_refused());

      await expectLater(call, throwsA(_is401));
      expect(await ApiService.readToken(), 'new');
      expect(loginRequests, 0);
    });

    test('during a trip, Login waits for the first call after it', () async {
      FlutterSecureStorage.setMockInitialValues({'token': 't1'});
      var tripRunning = true;
      ApiService.onSessionExpired = () {
        loginRequests++;
        return !tripRunning;
      };
      serve((_) => _refused());

      await expectLater(ApiService.getTrips(), throwsA(_is401));
      expect(loginRequests, 1); // declined: trip running
      expect(await ApiService.readToken(), isNull);

      tripRunning = false;
      sent.clear();
      await expectLater(ApiService.getTrips(), throwsA(_is401));
      expect(loginRequests, 2); // asked again, now accepted
      expect(sent, isEmpty, reason: 'no token: nothing to send');

      await expectLater(ApiService.getTrips(), throwsA(_is401));
      expect(loginRequests, 2, reason: 'Login is already open');
    });
  });

  test('sign in saves token and profile; sign out removes both', () async {
    serve((_) => _json({'token': 't9', 'user': _me}));

    final user = await ApiService.login(email: 'sara@example.com', password: 'pw');
    expect(user.name, 'Sara Adel');
    expect(ApiService.sessionVerified, isTrue);
    expect(await ApiService.readToken(), 't9');
    expect(await storage.read(key: 'user'), contains('Sara Adel'));

    await ApiService.logout();
    expect(ApiService.currentUser, isNull);
    expect(ApiService.sessionVerified, isFalse);
    expect(await ApiService.readToken(), isNull);
    expect(await storage.read(key: 'user'), isNull);
  });
}
