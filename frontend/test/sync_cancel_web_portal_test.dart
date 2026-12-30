import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend/main.dart';
import 'package:frontend/models/booking_time.dart';
import 'package:frontend/services/api_config.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/skin_photo.dart';
import 'package:frontend/services/token_store.dart';
import 'package:frontend/views/admin/admin_main_screen.dart';
import 'package:frontend/views/doctor/doctor_schedule_screen.dart';
import 'package:frontend/views/patient/appointment_dashboard_screen.dart';
import 'package:frontend/views/patient/login_screen.dart';
import 'package:frontend/views/patient/main_screen.dart';
import 'package:frontend/widgets/care_panel.dart';
import 'package:frontend/widgets/notifications_screen.dart';
import 'package:frontend/widgets/visit_detail_screen.dart';
import 'auth_test_support.dart';

Map<String, dynamic> _loginJson(String role) => {
  'accessToken': syntheticToken(
    DateTime.now().add(const Duration(minutes: 15)),
  ),
  'tokenType': 'Bearer',
  'expiresIn': 900,
  'account': accountJson(role),
};

Map<String, dynamic> _visitPayload({
  int state = 1,
  int revision = 1,
  bool canDoctorCancel = false,
  String? cancelSource,
  List<Map<String, dynamic>> events = const [],
}) => {
  'appointment': {
    'id': 19,
    'doctorId': 829,
    'doctorName': 'Bác sĩ Tổng Hợp',
    'apTime': '2099-05-10T01:30:00Z',
    'confirmCondition': state,
    'workflowStatus': state,
    'cancelSource': cancelSource,
    'permissions': {
      'canWrite': state == 6,
      'canCheckIn': state == 4,
      'canStart': state == 5,
      'canMiss': false,
      'canDoctorCancel': canDoctorCancel,
      'shiftOpen': true,
      'sameDay': true,
    },
    'revision': revision,
    'note': 'Bệnh nhân đăng ký khám da liễu',
  },
  'patient': {'name': 'Bệnh Nhân Tổng Hợp'},
  'encounter': null,
  'events': events,
  'aiReport': null,
};

Map<String, dynamic> _appointmentRow({
  int id = 19,
  int state = 1,
  String? cancelSource,
}) => {
  'id': id,
  'patientId': 731,
  'doctorId': 829,
  'doctorName': 'Bác sĩ Tổng Hợp',
  'apTime': '2099-05-10T01:30:00Z',
  'confirmCondition': state,
  'workflowStatus': state,
  'cancelSource': cancelSource,
  'revision': state == -2 ? 2 : 1,
  'note': 'Khám định kỳ',
};

Future<Uint8List> _sampleRgbaPng() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 16, 16),
    Paint()..color = const Color(0x8022AA99),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(16, 16);
  try {
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  tearDown(() async {
    ApiConfig.resetOverrideForTest();
  });

  group('Status labels, notifications and image detection', () {
    test('appointmentStatus and notificationTitle distinguish DOCTOR cancel', () {
      expect(appointmentStatus(-2, 'DOCTOR'), 'Bác sĩ đã hủy');
      expect(appointmentStatus(-2, 'ADMIN'), 'Cơ sở khám đã hủy');
      expect(appointmentStatus(-2, 'SELF'), 'Bệnh nhân đã hủy');
      expect(appointmentStatus(-2, 'CHANGE'), 'Bệnh nhân hủy do đổi ca');
      expect(appointmentStatus(-2), 'Đã hủy');

      expect(
        notificationTitle({
          'type': 'CLINIC_CANCEL',
          'cancelSource': 'DOCTOR',
        }),
        'Bác sĩ đã hủy lịch hẹn',
      );
      expect(
        notificationTitle({
          'type': 'CLINIC_CANCEL',
          'cancelSource': 'ADMIN',
        }),
        'Hủy do cơ sở khám',
      );
    });

    test('detectImageMimeType recognizes JPEG, PNG, WebP, HEIC and rejects invalid', () {
      final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 0, 0, 0, 0, 0, 0, 0, 0]);
      final png = Uint8List.fromList([
        0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13,
      ]);
      final webp = Uint8List.fromList(utf8.encode('RIFF1234WEBP'));
      final heic = Uint8List.fromList([
        0, 0, 0, 24, ...utf8.encode('ftypheic0000'),
      ]);
      final svg = Uint8List.fromList(utf8.encode('<svg xmlns="x"></svg>'));
      final pdf = Uint8List.fromList(utf8.encode('%PDF-1.7\n1 0 obj'));

      expect(detectImageMimeType(jpeg), 'image/jpeg');
      expect(detectImageMimeType(png), 'image/png');
      expect(detectImageMimeType(webp), 'image/webp');
      expect(detectImageMimeType(heic), 'image/heic');
      expect(detectImageMimeType(svg), isNull);
      expect(detectImageMimeType(pdf), isNull);
      expect(detectImageMimeType(Uint8List(8)), isNull);
    });

    test('privatePixels decodes real RGBA PNG and rejects invalid bytes', () async {
      final png = await _sampleRgbaPng();
      final out = await privatePixels(png);
      expect(detectImageMimeType(out), 'image/png');
      expect(out.length, greaterThan(20));

      await expectLater(
        () => privatePixels(Uint8List.fromList(utf8.encode('<svg/>'))),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        () => privatePixels(Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3, 4])),
        throwsA(isA<FormatException>()),
      );
    });

    test('hasValidStaticImageStructure rejects truncated/animated PNG, WebP and JPEG', () async {
      final png = await _sampleRgbaPng();
      // Valid PNG and PNG with trailing zero padding after IEND.
      expect(hasValidStaticImageStructure(png, 'image/png'), isTrue);
      expect(
        hasValidStaticImageStructure(
          Uint8List.fromList([...png, 0, 0, 0, 0]),
          'image/png',
        ),
        isTrue,
      );
      // Truncated PNG (missing IEND).
      expect(
        hasValidStaticImageStructure(
          png.sublist(0, png.length - 12),
          'image/png',
        ),
        isFalse,
      );
      // Animated PNG (acTL chunk right after IHDR).
      final apng = Uint8List.fromList([
        ...png.sublist(0, 33),
        0, 0, 0, 8, 0x61, 0x63, 0x54, 0x4c, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0,
        ...png.sublist(33),
      ]);
      expect(hasValidStaticImageStructure(apng, 'image/png'), isFalse);

      // Valid static WebP vs truncated WebP vs animated WebP.
      final validWebp = Uint8List.fromList([
        ...utf8.encode('RIFF'),
        12, 0, 0, 0, // RIFF size = 12 => total 20 bytes
        ...utf8.encode('WEBP'),
        ...utf8.encode('VP8 '),
        0, 0, 0, 0,
      ]);
      expect(hasValidStaticImageStructure(validWebp, 'image/webp'), isTrue);
      expect(
        hasValidStaticImageStructure(validWebp.sublist(0, 16), 'image/webp'),
        isFalse,
      );
      final animWebp = Uint8List.fromList([
        ...utf8.encode('RIFF'),
        14, 0, 0, 0,
        ...utf8.encode('WEBP'),
        ...utf8.encode('VP8X'),
        0, 0, 0, 0,
        0x02, 0, // animation flag bit set
      ]);
      expect(hasValidStaticImageStructure(animWebp, 'image/webp'), isFalse);

      // Valid JPEG vs truncated JPEG (even when APP1 EXIF contains FF D9).
      final validJpeg = Uint8List.fromList([
        0xff, 0xd8, // SOI
        0xff, 0xe1, 0x00, 0x06, 0xff, 0xd9, 0x00, 0x00, // APP1 with embedded FF D9
        0xff, 0xda, 0x00, 0x02, // SOS
        0x11, 0x22,
        0xff, 0xd9, // EOI
      ]);
      expect(hasValidStaticImageStructure(validJpeg, 'image/jpeg'), isTrue);
      final truncJpeg = validJpeg.sublist(0, validJpeg.length - 2);
      expect(hasValidStaticImageStructure(truncJpeg, 'image/jpeg'), isFalse);
    });
  });

  group('Real-device server URL configuration', () {
    test('probeServer verifies Hello World greeting, auto-detects /api and rejects HTML false positives', () async {
      final directClient = MockClient((req) async {
        if (req.url.toString() == 'http://192.168.1.10:3396/hello') {
          return http.Response('Hello World!', 200);
        }
        return http.Response('Not found', 404);
      });
      final direct = await ApiConfig.probeServer(
        'http://192.168.1.10:3396/',
        client: directClient,
      );
      expect(direct.ok, isTrue);
      expect(direct.resolvedUrl, 'http://192.168.1.10:3396');

      // Missing /api on Nginx/Cloudflare Tunnel: /hello returns SPA index.html (200), /api/hello returns Hello World!
      final nginxClient = MockClient((req) async {
        if (req.url.toString() == 'https://demo.trycloudflare.com/hello') {
          return http.Response('<!DOCTYPE html><html></html>', 200);
        }
        if (req.url.toString() == 'https://demo.trycloudflare.com/api/hello') {
          return http.Response('Hello World!', 200);
        }
        return http.Response('Not found', 404);
      });
      final autoApi = await ApiConfig.probeServer(
        'https://demo.trycloudflare.com',
        client: nginxClient,
      );
      expect(autoApi.ok, isTrue);
      expect(autoApi.resolvedUrl, 'https://demo.trycloudflare.com/api');

      // Unrelated HTML web server returning 200 everywhere must NOT be accepted.
      final wrongServer = MockClient((_) async => http.Response('<html>wrong</html>', 200));
      final rejected = await ApiConfig.probeServer(
        'https://unrelated.example.com',
        client: wrongServer,
      );
      expect(rejected.ok, isFalse);
      expect(rejected.resolvedUrl, isNull);
    });
    test('normalizeServerUrl validates LAN IP and HTTPS tunnel URLs', () {
      expect(
        ApiConfig.normalizeServerUrl('http://192.168.1.10:3396/'),
        'http://192.168.1.10:3396',
      );
      expect(
        ApiConfig.normalizeServerUrl('  https://demo.trycloudflare.com/api///  '),
        'https://demo.trycloudflare.com/api',
      );
      expect(ApiConfig.normalizeServerUrl(''), isNull);
      expect(ApiConfig.normalizeServerUrl('ftp://192.168.1.10:3396'), isNull);
      expect(ApiConfig.normalizeServerUrl('http://192.168.1.10:3396?x=1'), isNull);
      expect(ApiConfig.normalizeServerUrl('http://192.168.1.10:3396#top'), isNull);
      expect(ApiConfig.normalizeServerUrl('192.168.1.10:3396'), isNull);
    });

    test('setOverride and loadOverride persist and apply to ApiConfig.endpoint', () async {
      SharedPreferences.setMockInitialValues({});
      await ApiConfig.setOverride('http://192.168.1.88:3396/');
      expect(ApiConfig.hasCustomBaseUrl, isTrue);
      expect(ApiConfig.baseUrl, 'http://192.168.1.88:3396');
      expect(
        ApiConfig.endpoint('/auth/login').toString(),
        'http://192.168.1.88:3396/auth/login',
      );

      ApiConfig.resetOverrideForTest();
      expect(ApiConfig.hasCustomBaseUrl, isFalse);

      await ApiConfig.loadOverride();
      expect(ApiConfig.hasCustomBaseUrl, isTrue);
      expect(ApiConfig.baseUrl, 'http://192.168.1.88:3396');

      await ApiConfig.setOverride(null);
      expect(ApiConfig.hasCustomBaseUrl, isFalse);
    });

    testWidgets('Server config dialog validates and saves LAN URL on mobile portal', (t) async {
      SharedPreferences.setMockInitialValues({});
      final auth = mockAuth();
      ApiService.configure(auth);
      await t.pumpWidget(
        const MaterialApp(home: RoleSelectionScreen(allowAdminLogin: false)),
      );
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('server-config-button')));
      await t.pumpAndSettle();
      expect(find.text('Cấu hình địa chỉ máy chủ'), findsOneWidget);

      await t.enterText(find.byKey(const ValueKey('server-url-input')), 'ftp://bad');
      await t.tap(find.text('Lưu'));
      await t.pumpAndSettle();
      expect(find.text('Địa chỉ máy chủ không hợp lệ.'), findsOneWidget);

      await t.enterText(
        find.byKey(const ValueKey('server-url-input')),
        'https://clinic.trycloudflare.com/api/',
      );
      await t.tap(find.text('Lưu'));
      await t.pumpAndSettle();

      expect(ApiConfig.baseUrl, 'https://clinic.trycloudflare.com/api');
      expect(
        find.text('Máy chủ: https://clinic.trycloudflare.com/api'),
        findsOneWidget,
      );

      await t.pumpWidget(const SizedBox());
      ApiService.notificationCount.dispose();
      auth.dispose();
    });
  });

  group('Doctor direct cancel of confirmed appointment', () {
    testWidgets('Doctor cancels confirmed un-checked-in appointment with required reason', (t) async {
      var cancelled = false;
      Map<String, dynamic>? sentBody;
      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (r) async {
          if (r.url.path == '/auth/login') return jsonResponse(_loginJson('DOCTOR'));
          if (r.url.path == '/auth/me') return jsonResponse({'account': accountJson('DOCTOR')});
          if (r.url.path == '/visits/19/cancel' && r.method == 'POST') {
            sentBody = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
            cancelled = true;
            return jsonResponse(
              _visitPayload(
                state: -2,
                revision: 2,
                canDoctorCancel: false,
                cancelSource: 'DOCTOR',
                events: [
                  {
                    'action': 'CLINIC_CANCEL',
                    'reason': sentBody!['reason'],
                    'createdAt': '2099-05-09T09:00:00Z',
                  },
                ],
              ),
            );
          }
          if (r.url.path == '/visits/19') {
            return jsonResponse(
              _visitPayload(
                state: cancelled ? -2 : 1,
                revision: cancelled ? 2 : 1,
                canDoctorCancel: !cancelled,
                cancelSource: cancelled ? 'DOCTOR' : null,
              ),
            );
          }
          return jsonResponse({'count': 0});
        },
      );
      await auth.login('doctor', 'pass');
      ApiService.configure(auth);

      await t.pumpWidget(
        const MaterialApp(
          home: VisitDetailScreen(appointmentId: 19, isDoctor: true),
        ),
      );
      await t.pumpAndSettle();

      final cancelButton = find.byKey(const ValueKey('doctor-cancel-confirmed'));
      await t.scrollUntilVisible(
        cancelButton,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(cancelButton, findsOneWidget);

      await t.tap(cancelButton);
      await t.pumpAndSettle();

      // Submit button disabled when empty or whitespace-only.
      final submitFinder = find.widgetWithText(FilledButton, 'Xác nhận hủy lịch');
      expect(t.widget<FilledButton>(submitFinder).onPressed, isNull);

      await t.enterText(find.byKey(const ValueKey('doctor-cancel-reason')), '   ');
      await t.pump();
      expect(t.widget<FilledButton>(submitFinder).onPressed, isNull);

      await t.enterText(
        find.byKey(const ValueKey('doctor-cancel-reason')),
        'Bác sĩ có ca mổ đột xuất',
      );
      await t.pump();
      expect(t.widget<FilledButton>(submitFinder).onPressed, isNotNull);

      await t.tap(submitFinder);
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();

      expect(sentBody, {
        'expectedRevision': 1,
        'reason': 'Bác sĩ có ca mổ đột xuất',
      });
      expect(find.textContaining('Bác sĩ đã hủy'), findsWidgets);
      expect(
        find.text('Lý do hủy: Bác sĩ có ca mổ đột xuất'),
        findsOneWidget,
      );
      expect(cancelButton, findsNothing);

      await t.pumpWidget(const SizedBox());
      ApiService.notificationCount.dispose();
      auth.dispose();
    });

    testWidgets('Checked-in visit hides doctor direct cancel button', (t) async {
      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (r) async {
          if (r.url.path == '/auth/login') return jsonResponse(_loginJson('DOCTOR'));
          if (r.url.path == '/auth/me') return jsonResponse({'account': accountJson('DOCTOR')});
          if (r.url.path == '/visits/19') {
            return jsonResponse(_visitPayload(state: 5, canDoctorCancel: false));
          }
          return jsonResponse({'count': 0});
        },
      );
      await auth.login('doctor', 'pass');
      ApiService.configure(auth);

      await t.pumpWidget(
        const MaterialApp(
          home: VisitDetailScreen(appointmentId: 19, isDoctor: true),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('doctor-cancel-confirmed')), findsNothing);

      await t.pumpWidget(const SizedBox());
      ApiService.notificationCount.dispose();
      auth.dispose();
    });

    testWidgets('Doctor cancel 409 conflict auto-reloads latest server state and notifies user', (t) async {
      var visitsRead = 0;
      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (r) async {
          if (r.url.path == '/auth/login') return jsonResponse(_loginJson('DOCTOR'));
          if (r.url.path == '/auth/me') return jsonResponse({'account': accountJson('DOCTOR')});
          if (r.url.path == '/visits/19/cancel' && r.method == 'POST') {
            return jsonResponse({'code': 'STALE_APPOINTMENT'}, 409);
          }
          if (r.url.path == '/visits/19') {
            visitsRead++;
            return jsonResponse(
              visitsRead == 1
                  ? _visitPayload(state: 1, revision: 1, canDoctorCancel: true)
                  : _visitPayload(
                      state: -2,
                      revision: 2,
                      canDoctorCancel: false,
                      cancelSource: 'SELF',
                    ),
            );
          }
          return jsonResponse({'count': 0});
        },
      );
      await auth.login('doctor', 'pass');
      ApiService.configure(auth);

      await t.pumpWidget(
        const MaterialApp(
          home: VisitDetailScreen(appointmentId: 19, isDoctor: true),
        ),
      );
      await t.pumpAndSettle();

      final cancelButton = find.byKey(const ValueKey('doctor-cancel-confirmed'));
      await t.scrollUntilVisible(
        cancelButton,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(cancelButton);
      await t.pumpAndSettle();

      await t.enterText(
        find.byKey(const ValueKey('doctor-cancel-reason')),
        'Bận đột xuất',
      );
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'Xác nhận hủy lịch'));
      await t.pumpAndSettle();

      expect(visitsRead, 2);
      expect(find.textContaining('Bệnh nhân đã hủy'), findsWidgets);
      expect(cancelButton, findsNothing);
      expect(
        find.text('Lịch hẹn vừa thay đổi trên thiết bị khác. Đã tải lại trạng thái mới.'),
        findsOneWidget,
      );

      await t.pumpWidget(const SizedBox());
      ApiService.notificationCount.dispose();
      auth.dispose();
    });
  });

  group('Smart 8s auto-polling synchronization', () {
    testWidgets('Patient VisitDetailScreen auto-syncs doctor cancel within 8s and stops polling when cancelled', (t) async {
      var cancelledByDoctor = false;
      var visitReads = 0;
      final auth = mockAuth(
        handler: (r) async {
          if (r.url.path == '/auth/login') return jsonResponse(_loginJson('PATIENT'));
          if (r.url.path == '/auth/me') return jsonResponse({'account': accountJson('PATIENT')});
          if (r.url.path == '/notifications/unread-count') {
            return jsonResponse({'count': cancelledByDoctor ? 1 : 0});
          }
          if (r.url.path == '/visits/19') {
            visitReads++;
            return jsonResponse(
              _visitPayload(
                state: cancelledByDoctor ? -2 : 1,
                revision: cancelledByDoctor ? 2 : 1,
                cancelSource: cancelledByDoctor ? 'DOCTOR' : null,
                events: cancelledByDoctor
                    ? [
                        {
                          'action': 'CLINIC_CANCEL',
                          'reason': 'Bác sĩ bận công tác đột xuất',
                          'createdAt': '2099-05-09T10:00:00Z',
                        },
                      ]
                    : const [],
              ),
            );
          }
          return jsonResponse([]);
        },
      );
      await auth.login('patient', 'pass');
      ApiService.configure(auth);

      await t.pumpWidget(
        const MaterialApp(
          home: VisitDetailScreen(appointmentId: 19, isDoctor: false),
        ),
      );
      await t.pumpAndSettle();
      expect(visitReads, 1);
      expect(find.textContaining('Đã xác nhận'), findsWidgets);

      // Pause app lifecycle: polling must NOT fire while backgrounded.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(const Duration(seconds: 16));
      expect(visitReads, 1);

      // Return to foreground while still confirmed.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(visitReads, 2);
      expect(find.textContaining('Đã xác nhận'), findsWidgets);

      // Doctor cancels on another device while Patient keeps this screen open.
      cancelledByDoctor = true;
      await t.pump(const Duration(seconds: 8));
      await t.pumpAndSettle();
      expect(visitReads, 3);
      expect(find.textContaining('Bác sĩ đã hủy'), findsWidgets);
      expect(
        find.text('Lý do hủy: Bác sĩ bận công tác đột xuất'),
        findsOneWidget,
      );

      // Terminal state (-2) stops further polling.
      await t.pump(const Duration(seconds: 24));
      await t.pumpAndSettle();
      expect(visitReads, 3);

      await t.pumpWidget(const SizedBox());
      ApiService.notificationCount.dispose();
      auth.dispose();
    });

    testWidgets('Patient AppointmentScreen auto-polls when active and stops when inactive', (t) async {
      var cancelledByDoctor = false;
      var listReads = 0;
      final active = ValueNotifier<bool>(true);
      addTearDown(active.dispose);
      final auth = mockAuth(
        handler: (r) async {
          if (r.url.path == '/auth/login') return jsonResponse(_loginJson('PATIENT'));
          if (r.url.path == '/auth/me') return jsonResponse({'account': accountJson('PATIENT')});
          if (r.url.path == '/patient/731/appointments') {
            listReads++;
            return jsonResponse([
              _appointmentRow(
                id: 19,
                state: cancelledByDoctor ? -2 : 1,
                cancelSource: cancelledByDoctor ? 'DOCTOR' : null,
              ),
            ]);
          }
          if (r.url.path == '/notifications/unread-count') {
            return jsonResponse({'count': 0});
          }
          return jsonResponse([]);
        },
      );
      await auth.login('patient', 'pass');
      ApiService.configure(auth);

      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AppointmentScreen(activeListenable: active)),
        ),
      );
      await t.pumpAndSettle();
      expect(listReads, 1);
      expect(find.text('Đã xác nhận'), findsOneWidget);

      cancelledByDoctor = true;
      await t.pump(const Duration(seconds: 8));
      await t.pumpAndSettle();
      expect(listReads, 2);

      // Switch tab to inactive -> polling pauses.
      active.value = false;
      await t.pump();
      await t.pump(const Duration(seconds: 20));
      expect(listReads, 2);

      await t.pumpWidget(const SizedBox());
      ApiService.notificationCount.dispose();
      auth.dispose();
    });

    testWidgets('Patient MainScreen home _nextVisit updates automatically after doctor cancels', (t) async {
      var cancelledByDoctor = false;
      final auth = mockAuth(
        handler: (r) async {
          if (r.url.path == '/auth/login') return jsonResponse(_loginJson('PATIENT'));
          if (r.url.path == '/auth/me') return jsonResponse({'account': accountJson('PATIENT')});
          if (r.url.path == '/patient/731') {
            return jsonResponse({
              'id': 731,
              'name': 'Nguyễn Minh',
              'phone': '0912345678',
              'profileComplete': true,
            });
          }
          if (r.url.path == '/patient/731/appointments') {
            return jsonResponse([
              _appointmentRow(
                id: 19,
                state: cancelledByDoctor ? -2 : 1,
                cancelSource: cancelledByDoctor ? 'DOCTOR' : null,
              ),
            ]);
          }
          if (r.url.path == '/notifications/unread-count') {
            return jsonResponse({'count': 0});
          }
          return jsonResponse([]);
        },
      );
      await auth.login('patient', 'pass');
      ApiService.configure(auth);

      await t.pumpWidget(const MaterialApp(home: MainScreen()));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Bác sĩ Tổng Hợp'), findsOneWidget);

      cancelledByDoctor = true;
      await t.pump(const Duration(seconds: 8));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Bác sĩ Tổng Hợp'), findsNothing);

      await t.pumpWidget(const SizedBox());
      ApiService.notificationCount.dispose();
      auth.dispose();
    });

    testWidgets('Admin overview and StaffBell auto-sync doctor direct cancel alert', (t) async {
      var alertCount = 0;
      var cancelledCount = 0;
      final auth = mockAuth(
        role: 'ADMIN',
        handler: (r) async {
          if (r.url.path == '/auth/login') return jsonResponse(_loginJson('ADMIN'));
          if (r.url.path == '/auth/me') return jsonResponse({'account': accountJson('ADMIN')});
          if (r.url.path == '/admin/summary') {
            return jsonResponse({
              'date': '2099-05-10',
              'doctors': 4,
              'patients': 10,
              'appointments': 3,
              'statuses': [
                {'status': 1, 'count': 3 - cancelledCount},
                if (cancelledCount > 0) {'status': -2, 'count': cancelledCount},
              ],
            });
          }
          if (r.url.path == '/care/alerts') {
            return jsonResponse({
              'count': alertCount,
              'rows': alertCount == 0
                  ? []
                  : [
                      {
                        'key': 'e77',
                        'action': 'CLINIC_CANCEL',
                        'booking': 19,
                        'leave_id': null,
                        'created': '2099-05-09T10:00:00Z',
                        'seen': null,
                      },
                    ],
            });
          }
          if (r.url.path == '/care/read') return jsonResponse({'ok': true});
          if (r.url.path == '/admin/appointments/19') {
            return jsonResponse({
              'id': 19,
              'patientName': 'Bệnh Nhân Tổng Hợp',
              'doctorName': 'Bác sĩ Tổng Hợp',
              'apTime': '2099-05-10T01:30:00Z',
              'confirmCondition': -2,
              'workflowStatus': -2,
              'cancelSource': 'DOCTOR',
              'cancelReason': 'Bác sĩ có lịch mổ khẩn cấp',
              'address': 'Phòng 101',
            });
          }
          return jsonResponse([]);
        },
      );
      await auth.login('admin', 'pass');
      ApiService.configure(auth);

      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(actions: const [StaffBell(admin: true)]),
            body: const AdminMainScreen(),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byTooltip('Thông báo nội bộ'), findsOneWidget);
      expect(find.text('Đã xác nhận (3)'), findsOneWidget);

      // Doctor cancels appointment on another device -> Admin overview + StaffBell auto-poll within 8s.
      alertCount = 1;
      cancelledCount = 1;
      await t.pump(const Duration(seconds: 8));
      await t.pumpAndSettle();
      expect(find.text('Đã xác nhận (2)'), findsOneWidget);
      expect(find.text('Đã hủy (1)'), findsOneWidget);
      expect(find.text('1'), findsWidgets);

      // Opening StaffBell shows doctor-cancel label and navigates to admin record #19 with cancel reason.
      await t.tap(find.byTooltip('Thông báo nội bộ'));
      await t.pumpAndSettle();
      expect(find.textContaining('Bác sĩ đã hủy lịch hẹn'), findsOneWidget);

      await t.tap(find.textContaining('Bác sĩ đã hủy lịch hẹn'));
      await t.pumpAndSettle();
      expect(find.text('Hành chính lịch #19'), findsOneWidget);
      expect(find.text('Bác sĩ đã hủy'), findsOneWidget);
      expect(find.text('Bác sĩ có lịch mổ khẩn cấp'), findsOneWidget);

      await t.pumpWidget(const SizedBox());
      ApiService.notificationCount.dispose();
      auth.dispose();
    });

    testWidgets('NotificationsScreen renders doctor direct cancel title and reason', (t) async {
      final auth = mockAuth(
        handler: (r) async {
          if (r.url.path == '/auth/login') return jsonResponse(_loginJson('PATIENT'));
          if (r.url.path == '/auth/me') return jsonResponse({'account': accountJson('PATIENT')});
          if (r.url.path == '/notifications/unread-count') return jsonResponse({'count': 1});
          if (r.url.path == '/notifications') {
            return jsonResponse([
              {
                'id': 88,
                'type': 'CLINIC_CANCEL',
                'cancelSource': 'DOCTOR',
                'appointmentId': 19,
                'doctorId': 829,
                'doctorName': 'Bác sĩ Tổng Hợp',
                'reason': 'Bác sĩ đi hội chẩn khẩn cấp',
                'createdAt': '2099-05-09T10:00:00Z',
                'readAt': null,
              },
            ]);
          }
          return jsonResponse([]);
        },
      );
      await auth.login('patient', 'pass');
      ApiService.configure(auth);

      await t.pumpWidget(const MaterialApp(home: NotificationsScreen()));
      await t.pumpAndSettle();
      expect(find.text('Bác sĩ đã hủy lịch hẹn'), findsOneWidget);
      expect(find.textContaining('Bác sĩ đi hội chẩn khẩn cấp'), findsOneWidget);

      await t.pumpWidget(const SizedBox());
      ApiService.notificationCount.dispose();
      auth.dispose();
    });
  });

  group('Web 3-role portal login & session restore', () {
    testWidgets('allowAdminLogin opens 3-role selector and lets Admin log in directly', (t) async {
      final store = MemoryTokenStore();
      final auth = mockAuth(
        role: 'ADMIN',
        store: store,
        handler: (r) async {
          if (r.url.path == '/auth/login') return jsonResponse(_loginJson('ADMIN'));
          if (r.url.path == '/auth/me') return jsonResponse({'account': accountJson('ADMIN')});
          return jsonResponse([]);
        },
      );

      await t.pumpWidget(
        MyApp(
          auth: auth,
          adminWeb: false,
          allowAdminLogin: true,
          roleHomeBuilder: (account) => Text('PORTAL:${account.role.name}'),
        ),
      );
      await t.pumpAndSettle();

      // Default 3-role selector shows all 3 roles.
      expect(find.text('Chọn vai trò'), findsOneWidget);
      expect(find.text('Bệnh nhân'), findsOneWidget);
      expect(find.text('Bác sĩ'), findsOneWidget);
      expect(find.text('Quản trị viên'), findsOneWidget);

      // Tapping Quản trị viên opens Admin login form directly (not AdminWebGuide).
      await t.tap(find.text('Quản trị viên'));
      await t.pumpAndSettle();
      expect(find.text('Đăng nhập quản trị'), findsOneWidget);
      expect(find.text('‹  Đổi vai trò'), findsOneWidget);

      final fields = find.byType(TextField);
      await t.enterText(fields.at(0), 'admin');
      await t.enterText(fields.at(1), 'secret');
      await t.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
      await t.pumpAndSettle();

      expect(find.text('PORTAL:admin'), findsOneWidget);

      await t.pumpWidget(const SizedBox());
      ApiService.notificationCount.dispose();
      auth.dispose();
    });

    for (final role in ['PATIENT', 'DOCTOR', 'ADMIN']) {
      testWidgets('Web 3-role portal restores saved $role session on reload', (t) async {
        final store = MemoryTokenStore();
        await store.write(
          syntheticToken(DateTime.now().add(const Duration(minutes: 15))),
        );
        final auth = mockAuth(
          role: role,
          store: store,
          handler: (r) async {
            if (r.url.path == '/auth/me') {
              return jsonResponse({'account': accountJson(role)});
            }
            return jsonResponse([]);
          },
        );

        await t.pumpWidget(
          MyApp(
            auth: auth,
            adminWeb: false,
            allowAdminLogin: true,
            roleHomeBuilder: (account) => Text('RESTORED:${account.role.name}'),
          ),
        );
        await t.pumpAndSettle();

        expect(
          find.text('RESTORED:${role.toLowerCase()}'),
          findsOneWidget,
        );

        await t.pumpWidget(const SizedBox());
        ApiService.notificationCount.dispose();
        auth.dispose();
      });
    }
  });

  group('Prominent live status notifications (Patient & Doctor)', () {
    testWidgets(
      'Patient AppointmentScreen shows bell and live confirm/cancel banners',
      (t) async {
        var currentState = 0;
        String? currentCancelSource;
        final auth = mockAuth(
          role: 'PATIENT',
          handler: (r) async {
            if (r.url.path == '/auth/login') {
              return jsonResponse(_loginJson('PATIENT'));
            }
            if (r.url.path == '/auth/me') {
              return jsonResponse({'account': accountJson('PATIENT')});
            }
            if (r.url.path == '/patient/731/appointments') {
              return jsonResponse([
                _appointmentRow(
                  id: 19,
                  state: currentState,
                  cancelSource: currentCancelSource,
                ),
              ]);
            }
            if (r.url.path == '/notifications/unread-count') {
              return jsonResponse({'count': 2});
            }
            return jsonResponse([]);
          },
        );
        await auth.login('patient', 'secret');
        ApiService.configure(auth);

        await t.pumpWidget(
          const MaterialApp(home: Scaffold(body: AppointmentScreen())),
        );
        await t.pumpAndSettle();
        expect(find.byType(PatientNotificationBell), findsOneWidget);

        // Transition 0 -> 1 via 8s poll.
        currentState = 1;
        await t.pump(const Duration(seconds: 9));
        await t.pumpAndSettle();
        expect(find.text('Bác sĩ đã chấp nhận lịch #19'), findsWidgets);

        // Transition 1 -> -2 (Doctor cancel) via 8s poll.
        currentState = -2;
        currentCancelSource = 'DOCTOR';
        await t.pump(const Duration(seconds: 9));
        await t.pumpAndSettle();
        expect(find.text('Bác sĩ đã hủy lịch #19'), findsWidgets);

        await t.pumpWidget(const SizedBox());
        ApiService.notificationCount.dispose();
        auth.dispose();
      },
    );

    testWidgets(
      'Doctor DoctorScheduleScreen shows StaffBell and patient-cancel live banner',
      (t) async {
        var currentState = 1;
        String? currentCancelSource;
        final auth = mockAuth(
          role: 'DOCTOR',
          handler: (r) async {
            if (r.url.path == '/auth/login') {
              return jsonResponse(_loginJson('DOCTOR'));
            }
            if (r.url.path == '/auth/me') {
              return jsonResponse({'account': accountJson('DOCTOR')});
            }
            if (r.url.path == '/doctor/list-appointments/829') {
              return jsonResponse([
                {
                  ..._appointmentRow(
                    id: 19,
                    state: currentState,
                    cancelSource: currentCancelSource,
                  ),
                  'doctorId': 829,
                  'patient': {'name': 'Đỗ Ngọc Mai'},
                },
              ]);
            }
            if (r.url.path == '/care/alerts') {
              return jsonResponse({'count': 1, 'rows': []});
            }
            return jsonResponse([]);
          },
        );
        await auth.login('doctor', 'secret');
        ApiService.configure(auth);

        await t.pumpWidget(
          const MaterialApp(home: DoctorScheduleScreen()),
        );
        await t.pumpAndSettle();
        expect(find.byType(StaffBell), findsOneWidget);

        // Patient cancels externally -> Doctor sees clear alert on next 8s poll.
        currentState = -2;
        currentCancelSource = 'SELF';
        await t.pump(const Duration(seconds: 9));
        await t.pumpAndSettle();
        expect(find.text('Bệnh nhân đã hủy lịch #19'), findsWidgets);

        await t.pumpWidget(const SizedBox());
        ApiService.notificationCount.dispose();
        auth.dispose();
      },
    );

    testWidgets(
      'Doctor VisitDetailScreen shows clear SnackBars on confirm and cancel',
      (t) async {
        var state = 0;
        var revision = 0;
        final auth = mockAuth(
          role: 'DOCTOR',
          handler: (r) async {
            if (r.url.path == '/auth/login') {
              return jsonResponse(_loginJson('DOCTOR'));
            }
            if (r.url.path == '/auth/me') {
              return jsonResponse({'account': accountJson('DOCTOR')});
            }
            if (r.url.path == '/visits/19/confirm') {
              state = 1;
              revision = 1;
              return jsonResponse(
                _visitPayload(
                  state: state,
                  revision: revision,
                  canDoctorCancel: true,
                ),
              );
            }
            if (r.url.path == '/visits/19/cancel') {
              state = -2;
              revision = 2;
              return jsonResponse(
                _visitPayload(
                  state: state,
                  revision: revision,
                  cancelSource: 'DOCTOR',
                ),
              );
            }
            if (r.url.path == '/visits/19') {
              return jsonResponse(
                _visitPayload(
                  state: state,
                  revision: revision,
                  canDoctorCancel: state == 1,
                ),
              );
            }
            return jsonResponse([]);
          },
        );
        await auth.login('doctor', 'secret');
        ApiService.configure(auth);

        await t.pumpWidget(
          const MaterialApp(
            home: VisitDetailScreen(appointmentId: 19, isDoctor: true),
          ),
        );
        await t.pumpAndSettle();

        await t.ensureVisible(find.text('Xác nhận lịch'));
        await t.tap(find.text('Xác nhận lịch'));
        await t.pumpAndSettle();
        expect(find.text('Đã chấp nhận lịch hẹn #19'), findsOneWidget);

        await t.ensureVisible(find.text('Hủy lịch hẹn'));
        await t.tap(find.text('Hủy lịch hẹn'));
        await t.pumpAndSettle();
        await t.enterText(
          find.byKey(const ValueKey('doctor-cancel-reason')),
          'Bác sĩ có lịch đột xuất',
        );
        await t.pump();
        await t.tap(find.widgetWithText(FilledButton, 'Xác nhận hủy lịch'));
        await t.pumpAndSettle();
        expect(find.text('Đã hủy lịch hẹn #19'), findsOneWidget);

        await t.pumpWidget(const SizedBox());
        ApiService.notificationCount.dispose();
        auth.dispose();
      },
    );
  });
}
