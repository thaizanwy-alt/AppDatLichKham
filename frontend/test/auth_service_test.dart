import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:frontend/models/auth_model.dart';
import 'package:frontend/models/patient_model.dart';
import 'package:frontend/models/appointment_model.dart';
import 'package:frontend/services/api_client.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/auth_service.dart';
import 'package:frontend/services/healthcare_api.dart';
import 'package:frontend/services/token_store.dart';
import 'auth_test_support.dart';

class DelayedTokenStore extends MemoryTokenStore {
  final entered = Completer<void>();
  final release = Completer<void>();
  @override
  Future<void> write(String token) async {
    entered.complete();
    await release.future;
    await super.write(token);
  }
}

void main() {
  final clock = DateTime.utc(2030, 1, 1);
  test(
    'identity JSON roundtrips all roles and rejects invalid links/unknown roles',
    () {
      for (final role in ['PATIENT', 'DOCTOR', 'ADMIN']) {
        expect(
          AccountIdentity.fromJson(accountJson(role)).toJson(),
          accountJson(role),
        );
      }
      expect(
        () => AccountIdentity.fromJson(accountJson('ROOT')),
        throwsFormatException,
      );
      expect(
        () => AccountIdentity.fromJson({
          ...accountJson('PATIENT'),
          'patientId': null,
        }),
        throwsFormatException,
      );
      expect(
        () =>
            AccountIdentity.fromJson({...accountJson('ADMIN'), 'patientId': 4}),
        throwsFormatException,
      );
    },
  );
  test(
    'newly registered nullable profile does not invent birth date or gender',
    () {
      final patient = Patient.fromJson({
        'id': 731,
        'name': 'Synthetic',
        'phone': '0900000000',
      });
      expect(patient.birthDate, isNull);
      expect(patient.age, isNull);
      expect(patient.gender, Gender.unknown);
    },
  );
  test(
    'appointment timestamps display in local time and malformed dates are not fabricated',
    () {
      final timestamp = DateTime.utc(2030, 1, 1, 7);
      final appointment = Appointment.fromJson({
        'id': 952,
        'apTime': timestamp.toIso8601String(),
      });
      expect(appointment.apTime, timestamp.toLocal());
      expect(appointment.apTime.isUtc, false);
      expect(
        () => Appointment.fromJson({'id': 952, 'apTime': 'invalid'}),
        throwsFormatException,
      );
    },
  );
  test(
    'login verifies /me, sends exact contract and stores only token',
    () async {
      final requests = <http.Request>[];
      final store = MemoryTokenStore();
      final token = syntheticToken(clock.add(const Duration(minutes: 15)));
      final auth = mockAuth(
        store: store,
        now: () => clock,
        handler: (request) async {
          requests.add(request);
          if (request.url.path == '/auth/login')
            return jsonResponse({
              'accessToken': token,
              'tokenType': 'Bearer',
              'expiresIn': 900,
              'account': accountJson('PATIENT'),
            });
          return jsonResponse({'account': accountJson('DOCTOR')});
        },
      );
      addTearDown(auth.dispose);
      await auth.login(' doctor_name ', ' synthetic-password ');
      expect(requests[0].url.path, '/auth/login');
      expect(jsonDecode(requests[0].body), {
        'login': 'doctor_name',
        'password': ' synthetic-password ',
      });
      expect(requests[0].headers['Authorization'], isNull);
      expect(requests[1].headers['Authorization'], 'Bearer $token');
      expect(
        auth.account!.role,
        AccountRole.doctor,
      ); // Verified response decides navigation.
      expect(await store.read(), token);
    },
  );
  for (final status in [401, 500]) {
    test('login handles HTTP $status without creating a session', () async {
      final auth = mockAuth(handler: (_) async => jsonResponse({}, status));
      addTearDown(auth.dispose);
      await auth.restore();
      await expectLater(
        auth.login('test', 'synthetic-password'),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.kind,
            'kind',
            status == 401 ? ApiFailureKind.credentials : ApiFailureKind.server,
          ),
        ),
      );
      expect(auth.hasSession, false);
      expect(await auth.store.read(), isNull);
    });
  }
  test(
    'registration sends no role and does not implicitly authenticate',
    () async {
      final auth = mockAuth(
        handler: (request) async {
          expect(request.url.path, '/auth/register');
          expect((jsonDecode(request.body) as Map).keys.toSet(), {
            'name',
            'phone',
            'password',
          });
          return jsonResponse({'account': accountJson('PATIENT')}, 201);
        },
      );
      addTearDown(auth.dispose);
      expect(
        (await auth.register(
          'Synthetic',
          '0900000000',
          'synthetic-password',
        )).role,
        AccountRole.patient,
      );
      expect(auth.hasSession, false);
      expect(await auth.store.read(), isNull);
    },
  );
  test(
    'restore verifies identity using saved token, without login or local role',
    () async {
      final store = MemoryTokenStore();
      await store.write(syntheticToken(clock.add(const Duration(minutes: 10))));
      var calls = 0;
      final auth = mockAuth(
        store: store,
        now: () => clock,
        handler: (request) async {
          calls++;
          expect(request.url.path, '/auth/me');
          expect(request.headers['Authorization'], startsWith('Bearer '));
          return jsonResponse({'account': accountJson('ADMIN')});
        },
      );
      addTearDown(auth.dispose);
      await auth.restore();
      expect(calls, 1);
      expect(auth.account!.role, AccountRole.admin);
    },
  );
  for (final token in [
    syntheticToken(clock.subtract(const Duration(seconds: 1))),
    'malformed',
  ]) {
    test('expired or malformed stored token clears without HTTP', () async {
      final store = MemoryTokenStore();
      await store.write(token);
      var calls = 0;
      final auth = mockAuth(
        store: store,
        now: () => clock,
        handler: (_) async {
          calls++;
          return jsonResponse({});
        },
      );
      addTearDown(auth.dispose);
      await auth.restore();
      expect(auth.status, AuthStatus.anonymous);
      expect(calls, 0);
      expect(await store.read(), isNull);
    });
  }
  test('restore 401 clears saved token and requires login', () async {
    final store = MemoryTokenStore();
    await store.write(syntheticToken(clock.add(const Duration(minutes: 10))));
    final auth = mockAuth(
      store: store,
      now: () => clock,
      handler: (_) async => jsonResponse({}, 401),
    );
    addTearDown(auth.dispose);
    await auth.restore();
    expect(auth.status, AuthStatus.anonymous);
    expect(await store.read(), isNull);
  });
  for (final network in [true, false]) {
    test(
      'restore ${network ? 'network' : 'server'} failure keeps token for retry and hides medical UI',
      () async {
        final store = MemoryTokenStore();
        final token = syntheticToken(clock.add(const Duration(minutes: 10)));
        await store.write(token);
        var failing = true;
        final auth = mockAuth(
          store: store,
          now: () => clock,
          handler: (_) async {
            if (failing) {
              if (network)
                throw http.ClientException('synthetic network failure');
              return jsonResponse({}, 500);
            }
            return jsonResponse({'account': accountJson('PATIENT')});
          },
        );
        addTearDown(auth.dispose);
        await auth.restore();
        expect(auth.status, AuthStatus.unavailable);
        expect(auth.account, isNull);
        expect(await store.read(), token);
        failing = false;
        await auth.restore();
        expect(auth.hasSession, true);
      },
    );
  }
  test(
    'HTTP timeout is a network error and does not invalidate saved session',
    () async {
      final store = MemoryTokenStore();
      final token = syntheticToken(clock.add(const Duration(minutes: 10)));
      await store.write(token);
      final completer = Completer<http.Response>();
      final auth = AuthService(
        api: ApiClient(
          client: MockClient((_) => completer.future),
          timeout: const Duration(milliseconds: 5),
        ),
        store: store,
        now: () => clock,
      );
      addTearDown(auth.dispose);
      await auth.restore();
      expect(auth.status, AuthStatus.unavailable);
      expect(await store.read(), token);
      completer.complete(jsonResponse({'account': accountJson('PATIENT')}));
    },
  );
  test('logout clears session and late restore cannot reactivate it', () async {
    final store = MemoryTokenStore();
    await store.write(syntheticToken(clock.add(const Duration(minutes: 10))));
    final pending = Completer<http.Response>();
    final auth = mockAuth(
      store: store,
      now: () => clock,
      handler: (_) => pending.future,
    );
    addTearDown(auth.dispose);
    final restoring = auth.restore();
    await Future<void>.delayed(Duration.zero);
    await auth.logout();
    pending.complete(jsonResponse({'account': accountJson('PATIENT')}));
    await restoring;
    expect(auth.hasSession, false);
    expect(await store.read(), isNull);
  });
  test(
    'logout serializes with an in-flight secure-store write and cannot resurrect a session',
    () async {
      final store = DelayedTokenStore();
      final auth = mockAuth(store: store, now: () => clock);
      addTearDown(auth.dispose);
      final login = auth.login('synthetic', 'synthetic-password');
      await store.entered.future;
      final logout = auth.logout();
      store.release.complete();
      await Future.wait([login, logout]);
      expect(auth.hasSession, false);
      expect(await store.read(), isNull);
    },
  );
  test(
    'protected requests use verified Patient ID, attach token, and never turn 500 into empty data',
    () async {
      final requests = <http.Request>[];
      var fail = false;
      final token = syntheticToken(clock.add(const Duration(minutes: 10)));
      final store = MemoryTokenStore();
      await store.write(token);
      final auth = mockAuth(
        store: store,
        now: () => clock,
        handler: (request) async {
          requests.add(request);
          if (request.url.path == '/auth/me')
            return jsonResponse({'account': accountJson('PATIENT')});
          return jsonResponse([], fail ? 500 : 200);
        },
      );
      addTearDown(auth.dispose);
      await auth.restore();
      ApiService.configure(auth);
      expect(await ApiService.getPatientAppointments(1), isEmpty);
      expect(requests.last.url.path, '/patient/731/appointments');
      expect(requests.last.headers['Authorization'], 'Bearer $token');
      fail = true;
      await expectLater(
        ApiService.getAppointments(),
        throwsA(isA<ApiFailure>()),
      );
      expect(auth.hasSession, true);
    },
  );
  test(
    'Doctor schedule requests use verified doctor profile, not caller ID',
    () async {
      final store = MemoryTokenStore();
      await store.write(syntheticToken(clock.add(const Duration(minutes: 10))));
      String? path;
      final auth = mockAuth(
        store: store,
        now: () => clock,
        handler: (request) async {
          path = request.url.path;
          return jsonResponse(
            path == '/auth/me' ? {'account': accountJson('DOCTOR')} : [],
          );
        },
      );
      addTearDown(auth.dispose);
      await auth.restore();
      ApiService.configure(auth);
      await ApiService.getUnacceptedAppointments(1);
      expect(path, '/doctor/list-unAcpappointment/829');
      await ApiService.getAcceptedAppointments(2);
      expect(path, '/doctor/list-appointment/829');
    },
  );
  test('protected 401 invalidates session, whereas 403 preserves it', () async {
    final store = MemoryTokenStore();
    await store.write(syntheticToken(clock.add(const Duration(minutes: 10))));
    var status = 403;
    final auth = mockAuth(
      store: store,
      now: () => clock,
      handler: (request) async => request.url.path == '/auth/me'
          ? jsonResponse({'account': accountJson('PATIENT')})
          : jsonResponse({}, status),
    );
    addTearDown(auth.dispose);
    await auth.restore();
    await expectLater(
      auth.api.json('GET', '/patient/731'),
      throwsA(isA<ApiFailure>()),
    );
    expect(auth.hasSession, true);
    status = 401;
    await expectLater(
      auth.api.json('GET', '/patient/731'),
      throwsA(isA<ApiFailure>()),
    );
    expect(auth.status, AuthStatus.anonymous);
    expect(await store.read(), isNull);
  });
  for (final status in [200, 403, 404]) {
    test(
      'PDF HTTP $status uses protected appointment endpoint without URL token',
      () async {
        final store = MemoryTokenStore();
        final token = syntheticToken(clock.add(const Duration(minutes: 10)));
        await store.write(token);
        final auth = mockAuth(
          store: store,
          now: () => clock,
          handler: (request) async {
            if (request.url.path == '/auth/me')
              return jsonResponse({'account': accountJson('PATIENT')});
            expect(request.url.path, '/appointments/952/pdf');
            expect(request.url.hasQuery, false);
            expect(request.headers['Authorization'], 'Bearer $token');
            return status == 200
                ? http.Response.bytes(
                    Uint8List.fromList(utf8.encode('%PDF-synthetic')),
                    200,
                    headers: {'content-type': 'application/pdf'},
                  )
                : jsonResponse({}, status);
          },
        );
        addTearDown(auth.dispose);
        await auth.restore();
        if (status == 200) {
          expect(
            String.fromCharCodes(await HealthcareApi(auth).pdf(952)),
            startsWith('%PDF-'),
          );
        } else {
          await expectLater(
            HealthcareApi(auth).pdf(952),
            throwsA(isA<ApiFailure>()),
          );
        }
      },
    );
  }
  test('PDF rejects HTML masquerading as a document', () async {
    final store = MemoryTokenStore();
    await store.write(syntheticToken(clock.add(const Duration(minutes: 10))));
    final auth = mockAuth(
      store: store,
      now: () => clock,
      handler: (request) async => request.url.path == '/auth/me'
          ? jsonResponse({'account': accountJson('PATIENT')})
          : http.Response(
              '<html>not pdf</html>',
              200,
              headers: {'content-type': 'text/html'},
            ),
    );
    addTearDown(auth.dispose);
    await auth.restore();
    await expectLater(
      HealthcareApi(auth).pdf(952),
      throwsA(
        isA<ApiFailure>().having(
          (e) => e.kind,
          'kind',
          ApiFailureKind.protocol,
        ),
      ),
    );
  });
}
