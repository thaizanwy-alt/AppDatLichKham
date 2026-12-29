import 'package:frontend/services/api_config.dart';
import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:http/http.dart' as http;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend/main.dart';
import 'package:frontend/models/doctor_model.dart';
import 'package:frontend/models/booking_time.dart';
import 'package:frontend/models/booking_availability.dart';
import 'package:frontend/views/patient/login_screen.dart';
import 'package:frontend/views/patient/register_screen.dart';
import 'package:frontend/services/api_client.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/token_store.dart';
import 'package:frontend/models/auth_model.dart';
import 'package:frontend/views/patient/main_screen.dart';
import 'package:frontend/views/doctor/doctor_main_screen.dart';
import 'package:frontend/views/doctor/doctor_schedule_screen.dart';
import 'package:frontend/views/admin/admin_main_screen.dart';
import 'package:frontend/views/admin/admin_surface.dart';
import 'package:frontend/views/patient/medical_history_screen.dart';
import 'package:frontend/widgets/pdf_download.dart';
import 'auth_test_support.dart';

Future<void> _capturePreview(
  WidgetTester tester,
  GlobalKey key,
  String file,
) async {
  final dir = Platform.environment['ADMIN_UI_CAPTURE_DIR'];
  if (dir == null) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File('$dir/$file').writeAsBytes(data.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  testWidgets('Admin displays leap day without rewriting API date', (t) async {
    final raw = TextEditingController(text: '2000-02-29');
    addTearDown(raw.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminCalendarField(controller: raw, label: 'Ngày cấp'),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('29/02/2000'), findsOneWidget);
    await t.tap(find.text('29/02/2000'));
    await t.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(raw.text, '2000-02-29');
    await t.tap(find.byTooltip('Bỏ ngày cấp'));
    await t.pumpAndSettle();
    expect(raw.text, isEmpty);
    expect(find.text('Chọn ngày'), findsOneWidget);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  late bool previousRuntimeFetching;

  setUpAll(() async {
    previousRuntimeFetching = GoogleFonts.config.allowRuntimeFetching;
    GoogleFonts.config.allowRuntimeFetching = false;

    final iconFont = Platform.environment['ADMIN_UI_MATERIAL_FONT'];
    if (iconFont != null) {
      final bytes = await File(iconFont).readAsBytes();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }

    // Interaction tests, not font/golden tests: reuse a repository font as a
    // local stand-in. No downloads, package internals or production edits.
    final fontBytes = File(
      '../backend/fonts/Roboto-regular.ttf',
    ).readAsBytesSync();
    final fontData = ByteData.sublistView(fontBytes);
    final fontAssets = <String, List<Map<String, String>>>{
      for (final variant in [
        'Thin',
        'ExtraLight',
        'Light',
        'Regular',
        'Medium',
        'SemiBold',
        'Bold',
        'ExtraBold',
        'Black',
      ])
        'test-fonts/BeVietnamPro-$variant.ttf': [
          {'asset': 'test-fonts/BeVietnamPro-$variant.ttf'},
        ],
    };
    const decoration = 'assets/auth/admin-decoration.png';
    const clinic = 'assets/patient/clinic-demo.png';
    for (final asset in [
      'assets/brand/medai.png',
      for (final icon in [
        'home',
        'calendar',
        'user',
        'users',
        'clock',
        'refresh',
        'arrow',
        'search',
        'logout',
        'file',
      ])
        'assets/doctor/$icon.png',
    ]) {
      fontAssets[asset] = [
        {'asset': asset},
      ];
    }
    fontAssets[clinic] = [
      {'asset': clinic},
    ];
    fontAssets[decoration] = [
      {'asset': decoration},
    ];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', (message) async {
          final key = utf8.decode(
            message!.buffer.asUint8List(
              message.offsetInBytes,
              message.lengthInBytes,
            ),
          );
          if (key == 'AssetManifest.bin') {
            return const StandardMessageCodec().encodeMessage(fontAssets);
          }
          if (key == decoration ||
              key == clinic ||
              fontAssets.containsKey(key) && key.endsWith('.png')) {
            return ByteData.sublistView(File(key).readAsBytesSync());
          }
          if (fontAssets.containsKey(key)) return fontData;
          return null;
        });
  });

  tearDownAll(() {
    GoogleFonts.config.allowRuntimeFetching = previousRuntimeFetching;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', null);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('doctor JSON preserves dateOfBirth values and null', () {
    final withDate = Doctor.fromJson({
      'id': 7,
      'name': 'Synthetic Doctor',
      'age': 40,
      'dateOfBirth': '1984-03-12T09:30:00.000Z',
      'phone': '',
      'address': '',
      'email': '',
      'gender': '',
    });
    expect(
      withDate.dateOfBirth?.toUtc().toIso8601String(),
      '1984-03-12T09:30:00.000Z',
    );
    expect(withDate.toJson()['dateOfBirth'], '1984-03-12T09:30:00.000Z');

    final withoutDate = Doctor.fromJson({
      'id': 8,
      'name': 'Synthetic Doctor Null',
      'age': 0,
      'dateOfBirth': null,
      'phone': '',
      'address': '',
      'email': '',
      'gender': '',
    });
    expect(withoutDate.dateOfBirth, isNull);
    expect(withoutDate.toJson()['dateOfBirth'], isNull);
  });

  testWidgets('MedAI displays Vietnamese date controls and 24-hour time', (
    tester,
  ) async {
    await tester.pumpWidget(MyApp(auth: mockAuth()));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(Navigator).first);
    expect(Localizations.localeOf(context).languageCode, 'vi');
    expect(MediaQuery.alwaysUse24HourFormatOf(context), isTrue);
    final strings = MaterialLocalizations.of(context);
    expect(strings.cancelButtonLabel.toLowerCase(), anyOf('hủy', 'huỷ'));
    expect(strings.datePickerHelpText.toLowerCase(), contains('ngày'));
  });

  Future<void> pumpLogin(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = mockAuth();
    addTearDown(auth.dispose);
    await tester.pumpWidget(MyApp(auth: auth));
    await tester.runAsync(() => GoogleFonts.pendingFonts());
    await tester.pumpAndSettle();
  }

  testWidgets('logged-out app offers role selection before the patient form', (
    tester,
  ) async {
    await pumpLogin(tester);
    expect(find.byType(RoleSelectionScreen), findsOneWidget);
    await tester.tap(find.text('Bệnh nhân'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('Chưa có tài khoản bệnh nhân?'), findsOneWidget);
    expect(find.text('Số điện thoại hoặc tên đăng nhập'), findsOneWidget);
    expect(find.text('Mật khẩu'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    final passwordField = tester.widget<TextField>(find.byType(TextField).last);
    expect(passwordField.obscureText, isTrue);
    expect(find.widgetWithText(FilledButton, 'Đăng nhập'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty login shows validation and stays on the form', (
    tester,
  ) async {
    await pumpLogin(tester);
    expect(find.byType(RoleSelectionScreen), findsOneWidget);
    await tester.tap(find.text('Bệnh nhân'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
    await tester.pumpAndSettle();

    expect(find.text('Vui lòng nhập tài khoản và mật khẩu.'), findsOneWidget);
    expect(find.byType(LoginScreen), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('isLoggedIn'), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('registration opens and can return to login', (tester) async {
    await pumpLogin(tester);
    expect(find.byType(RoleSelectionScreen), findsOneWidget);
    await tester.tap(find.text('Bệnh nhân'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Đăng ký tài khoản'));
    await tester.pumpAndSettle();

    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(find.text('Tạo tài khoản bệnh nhân'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(3));

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(RegisterScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'wrong portal rejects the verified role and changing roles clears password',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = mockAuth(role: 'DOCTOR');
      addTearDown(auth.dispose);
      await tester.pumpWidget(MyApp(auth: auth));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Bệnh nhân'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'synthetic-doctor');
      await tester.enterText(find.byType(TextField).last, 'synthetic-password');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Tài khoản thuộc vai trò Bác sĩ'),
        findsOneWidget,
      );
      expect(auth.account, isNull);
      expect(await auth.store.read(), isNull);

      await tester.enterText(find.byType(TextField).last, 'discard-this');
      await tester.tap(find.textContaining('Đổi vai trò'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bác sĩ'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).last).controller!.text,
        isEmpty,
      );
      expect(find.text('Đăng ký tài khoản'), findsNothing);
      await tester.tap(find.textContaining('Đổi vai trò'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quản trị viên'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(FilledButton, 'Mở Admin Web'),
        ApiConfig.webAddress(ApiConfig.adminWebUrl) == null
            ? findsNothing
            : findsOneWidget,
      );
      expect(find.text('Mở trên laptop'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    },
  );

  testWidgets('a previously stored Admin session is cleared on mobile', (
    tester,
  ) async {
    final store = MemoryTokenStore();
    await store.write(
      syntheticToken(DateTime.now().add(const Duration(minutes: 10))),
    );
    final auth = mockAuth(role: 'ADMIN', store: store);
    addTearDown(auth.dispose);
    await tester.pumpWidget(MyApp(auth: auth));
    await tester.pumpAndSettle();
    expect(find.byType(RoleSelectionScreen), findsOneWidget);
    expect(find.byType(AdminMainScreen), findsNothing);
    expect(await store.read(), isNull);
  });
  test('production role router connects Patient, Doctor and Admin screens', () {
    expect(
      verifiedRoleHome(AccountIdentity.fromJson(accountJson('PATIENT'))),
      isA<MainScreen>(),
    );
    expect(
      verifiedRoleHome(AccountIdentity.fromJson(accountJson('DOCTOR'))),
      isA<DoctorMainScreen>(),
    );
    expect(
      verifiedRoleHome(AccountIdentity.fromJson(accountJson('ADMIN'))),
      isA<AdminMainScreen>(),
    );
  });
  testWidgets(
    'legacy preferences cannot authenticate or assign an Admin role',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'isLoggedIn': true,
        'patientId': 1,
        'role': 'ADMIN',
      });
      final auth = mockAuth();
      addTearDown(auth.dispose);
      await tester.pumpWidget(MyApp(auth: auth));
      await tester.runAsync(() => GoogleFonts.pendingFonts());
      await tester.pumpAndSettle();
      expect(find.byType(RoleSelectionScreen), findsOneWidget);
      expect(auth.account, isNull);
    },
  );

  testWidgets(
    'Admin account checks password confirmation and ends the session after saving',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final account = accountJson('ADMIN');
      final token = syntheticToken(
        DateTime.now().add(const Duration(minutes: 15)),
      );
      const password = 'synthetic-new-password';
      final updates = <Map<String, dynamic>>[];
      final auth = mockAuth(
        handler: (request) async {
          switch (request.url.path) {
            case '/auth/login':
              return jsonResponse({
                'accessToken': token,
                'tokenType': 'Bearer',
                'expiresIn': 900,
                'account': account,
              });
            case '/auth/me':
              return jsonResponse({'account': account});
            case '/admin/summary':
              return jsonResponse({
                'date': '2026-11-06',
                'doctors': 4,
                'patients': 6,
                'appointments': 0,
                'statuses': [],
              });
            case '/auth/admin-account':
              if (request.method == 'PATCH') {
                updates.add(jsonDecode(request.body) as Map<String, dynamic>);
                return jsonResponse({'updated': true});
              }
              return jsonResponse({'login': 'synthetic-admin'});
          }
          return jsonResponse({}, 404);
        },
      );
      addTearDown(auth.dispose);
      await tester.pumpWidget(MyApp(auth: auth, adminWeb: true));
      await tester.runAsync(() => GoogleFonts.pendingFonts());
      await tester.pumpAndSettle();
      final loginTheme = Theme.of(tester.element(find.byType(TextField).first));
      expect(loginTheme.textTheme.bodyMedium?.fontFamily, 'Roboto');
      await tester.enterText(find.byType(TextField).first, 'synthetic-admin');
      await tester.enterText(find.byType(TextField).last, 'synthetic-password');
      await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
      await tester.pumpAndSettle();
      expect(find.text('Tổng quan Admin'), findsOneWidget);
      await tester.tap(find.text('Tài khoản của tôi'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(1), 'synthetic-password');
      await tester.enterText(fields.at(2), password);
      await tester.enterText(fields.at(3), 'synthetic-mismatch');
      await tester.tap(find.text('Lưu thay đổi'));
      await tester.pumpAndSettle();
      expect(updates, isEmpty);
      await tester.enterText(fields.at(3), password);
      await tester.tap(find.text('Lưu thay đổi'));
      await tester.pumpAndSettle();
      expect(updates.single['newPassword'], password);
      expect(auth.account, isNull);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('Tổng quan Admin'), findsNothing);
    },
  );

  for (final largeText in [false, true]) {
    testWidgets(
      'Admin overview and doctor directory fit ${largeText ? 'narrow large text' : 'LDPlayer'}',
      (tester) async {
        tester.view.devicePixelRatio = largeText ? 1 : 2;
        tester.view.physicalSize = largeText
            ? const Size(320, 640)
            : const Size(720, 1280);
        tester.platformDispatcher.textScaleFactorTestValue = largeText ? 2 : 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        const name = 'Nguyễn Minh Anh';
        const longName = '$name Phạm Hoàng Thị Lan Hương Nguyễn Quốc Bảo';
        final doctorName = largeText ? longName : name;
        final today = bookingDate(clinicNow());
        final store = MemoryTokenStore();
        await store.write(
          syntheticToken(DateTime.now().add(const Duration(minutes: 15))),
        );
        final openedAppointments = <Map<String, String>>[];
        final captureKey = GlobalKey();
        var failDoctors = false;
        final patient = {
          'id': 273,
          'name': 'Nguyễn Hoài An',
          'accountStatus': 'ACTIVE',
          'gender': 'Nữ',
        };
        final appointment = {
          'id': 415,
          'doctorId': 147,
          'patientId': 273,
          'patientName': patient['name'],
          'doctorName': doctorName,
          'confirmCondition': 0,
          'apTime': '${today}T09:00:00+07:00',
        };
        final auth = mockAuth(
          store: store,
          handler: (request) async {
            switch (request.url.path) {
              case '/auth/me':
                return jsonResponse({'account': accountJson('ADMIN')});
              case '/admin/summary':
                return jsonResponse({
                  'date': today,
                  'doctors': 3,
                  'patients': 24,
                  'appointments': 8,
                  'statuses': [
                    {'status': 0, 'count': 3},
                    {'status': 1, 'count': 5},
                  ],
                });
              case '/admin/doctors':
                if (failDoctors) return jsonResponse({}, 500);
                return jsonResponse([
                  {
                    'id': 147,
                    'name': doctorName,
                    'specialty': 'Nội tổng hợp',
                    'active': true,
                    'login': 'doctor-demo',
                    'experience': 8,
                    'description': 'Khám và tư vấn chăm sóc sức khỏe ban đầu.',
                  },
                  {
                    'id': 148,
                    'name': 'Trần Hải Yến',
                    'specialty': 'Da liễu',
                    'active': false,
                  },
                  {
                    'id': 149,
                    'name': 'Lê Quang Huy',
                    'specialty': 'Tai Mũi Họng',
                    'active': false,
                    'archivedAt': '2026-11-03',
                  },
                ]);
              case '/admin/appointments':
                openedAppointments.add(request.url.queryParameters);
                return jsonResponse({
                  'rows': [appointment],
                  'hasMore': false,
                });
              case '/admin/appointments/415':
                return jsonResponse(appointment);
              case '/admin/patients':
                return jsonResponse({
                  'rows': [
                    patient,
                    {
                      'id': 275,
                      'name': 'Trần Nhật Vy',
                      'accountStatus': 'LOCKED',
                    },
                  ],
                  'hasMore': false,
                });
              case '/admin/patients/273':
                return jsonResponse(patient);
              case '/admin/doctors/149/credentials':
              case '/admin/doctors/147/credentials':
                return jsonResponse([
                  {
                    'id': 3,
                    'kind': 'DEGREE',
                    'title': 'Bằng bác sĩ đa khoa',
                    'issuer': 'Trường Đại học Y (demo)',
                    'issuedOn': '2018-06-15',
                    'isPublic': true,
                    'hasProof': true,
                  },
                  {
                    'id': 4,
                    'kind': 'CERTIFICATE',
                    'title': 'Chứng chỉ đào tạo liên tục',
                    'isPublic': false,
                    'hasProof': false,
                  },
                ]);
              case '/auth/admin-account':
                return jsonResponse({'login': 'admin-demo'});
            }
            return jsonResponse({}, 404);
          },
        );
        addTearDown(auth.dispose);
        Future<void> capture(String file) async {
          if (!largeText) await _capturePreview(tester, captureKey, file);
        }

        await tester.pumpWidget(
          RepaintBoundary(
            key: captureKey,
            child: MyApp(auth: auth, adminWeb: true),
          ),
        );
        await tester.runAsync(() => GoogleFonts.pendingFonts());
        await tester.pumpAndSettle();
        expect(find.text('Tổng quan Admin'), findsOneWidget);
        expect(find.text('Lịch khám hôm nay'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await capture('admin-tong-quan-720x1280.png');
        if (!largeText) {
          await tester.tap(find.text('Lịch khám hôm nay'));
          await tester.pumpAndSettle();
          expect(openedAppointments.single['date'], today);
          expect(openedAppointments.single['status'], isNull);
          await capture('admin-lich-kham-720x1280.png');
          await tester.tap(find.text('Nguyễn Hoài An'));
          await tester.pumpAndSettle();
          expect(find.text('Hành chính lịch #415'), findsOneWidget);
          expect(find.text('Chờ duyệt'), findsOneWidget);
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Chờ duyệt (3)'));
          await tester.pumpAndSettle();
          expect(openedAppointments.last['status'], '0');
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text('Bác sĩ'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bác sĩ'));
        await tester.pumpAndSettle();
        expect(find.text('Quản lý bác sĩ'), findsOneWidget);
        expect(find.text('Thêm bác sĩ'), findsOneWidget);
        expect(find.byIcon(Icons.person_outline), findsWidgets);
        expect(tester.takeException(), isNull);
        await capture('admin-danh-sach-bac-si-720x1280.png');
        final lastDoctor = find.text('Lê Quang Huy');
        await tester.scrollUntilVisible(
          lastDoctor,
          220,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
        await tester.pumpAndSettle();
        final lastCard = find.ancestor(
          of: lastDoctor,
          matching: find.byType(AdminSurface),
        );
        expect(
          tester.getBottomRight(lastCard).dy,
          lessThan(tester.getTopLeft(find.text('Thêm bác sĩ')).dy),
        );
        expect(lastDoctor.hitTestable(), findsOneWidget);
        if (!largeText) {
          await tester.tap(lastDoctor);
          await tester.pumpAndSettle();
          expect(find.text('Sửa hồ sơ'), findsNothing);
          await tester.ensureVisible(find.text('Bằng cấp và chứng chỉ'));
          await tester.tap(find.text('Bằng cấp và chứng chỉ'));
          await tester.pumpAndSettle();
          expect(find.textContaining('Hồ sơ đã lưu trữ'), findsOneWidget);
          expect(find.text('Xem minh chứng'), findsOneWidget);
          expect(find.text('Chưa có minh chứng.'), findsOneWidget);
          expect(find.text('Thêm bằng cấp hoặc chứng chỉ'), findsNothing);
          expect(find.text('Tải minh chứng'), findsNothing);
          expect(find.byTooltip('Thao tác bằng cấp'), findsNothing);
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
        }
        if (largeText) {
          await tester.scrollUntilVisible(
            find.text(doctorName),
            -180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(find.text(doctorName));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await auth.logout();
          await tester.pumpAndSettle();
          return;
        }
        await tester.ensureVisible(find.byType(TextField));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'nguyen minh anh');
        await tester.pumpAndSettle();
        expect(find.text(doctorName), findsOneWidget);
        expect(find.text('Trần Hải Yến'), findsNothing);
        await tester.tap(find.text(doctorName));
        await tester.pumpAndSettle();
        expect(find.text('Bác sĩ BS-147'), findsOneWidget);
        await capture('admin-chi-tiet-bac-si-720x1280.png');
        await tester.tap(find.text('Sửa hồ sơ'));
        await tester.pumpAndSettle();
        expect(find.text('Sửa hồ sơ bác sĩ'), findsOneWidget);
        await capture('admin-sua-bac-si-720x1280.png');
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bằng cấp và chứng chỉ'));
        await tester.pumpAndSettle();
        expect(find.text('Xem minh chứng'), findsOneWidget);
        expect(find.text('Tải minh chứng'), findsOneWidget);
        await capture('admin-minh-chung-720x1280.png');
        await tester.tap(find.byTooltip('Thao tác bằng cấp').first);
        await tester.pumpAndSettle();
        expect(find.text('Thay tệp'), findsOneWidget);
        expect(find.text('Gỡ tệp minh chứng'), findsOneWidget);
        await tester.tap(find.text('Sửa thông tin'));
        await tester.pumpAndSettle();
        expect(find.text('Bằng cấp hoặc chứng chỉ'), findsOneWidget);
        await tester.tap(find.text('Quay lại'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('nguyen minh anh'), findsOneWidget);
        await tester.tap(find.byType(DropdownButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Đã khóa').last);
        await tester.pumpAndSettle();
        expect(find.text('Không có bác sĩ phù hợp.'), findsOneWidget);
        failDoctors = true;
        await tester.tap(find.byTooltip('Làm mới'));
        await tester.pumpAndSettle();
        expect(find.text('Thử lại'), findsOneWidget);
        failDoctors = false;
        await tester.tap(find.text('Thử lại'));
        await tester.pumpAndSettle();
        expect(find.text('Không có bác sĩ phù hợp.'), findsOneWidget);
        await tester.tap(find.text('Thêm bác sĩ'));
        await tester.pumpAndSettle();
        expect(find.text('Thêm bác sĩ'), findsOneWidget);
        expect(find.text('Tên đăng nhập'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bệnh nhân'));
        await tester.pumpAndSettle();
        expect(find.text('Quản lý bệnh nhân'), findsOneWidget);
        await capture('admin-benh-nhan-720x1280.png');
        await tester.tap(find.text('Nguyễn Hoài An'));
        await tester.pumpAndSettle();
        expect(find.text('Hành chính bệnh nhân PN-273'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Tài khoản của tôi'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tài khoản của tôi'));
        await tester.pumpAndSettle();
        expect(find.text('Thông tin đăng nhập'), findsOneWidget);
        await capture('admin-tai-khoan-720x1280.png');
        expect(tester.takeException(), isNull);
        await auth.logout();
        await tester.pumpAndSettle();
      },
    );
  }

  for (final doctor in [false, true]) {
    testWidgets(
      '${doctor ? 'Doctor schedule' : 'Patient results'} renders readable clinical cards',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1280);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final key = GlobalKey();
        final role = doctor ? 'DOCTOR' : 'PATIENT';
        final row = {
          'id': 415,
          'doctorId': 829,
          'patientId': 731,
          'doctorName': 'Nguyễn Minh Anh',
          'patientName': 'Nguyễn Hoài An',
          'apTime': '2026-11-06T09:00:00+07:00',
          'confirmCondition': doctor ? 0 : 2,
          'followupRecommendationId': 2,
        };
        final auth = mockAuth(
          handler: (request) async {
            switch (request.url.path) {
              case '/auth/login':
                return jsonResponse({
                  'accessToken': syntheticToken(
                    DateTime.now().add(const Duration(minutes: 15)),
                  ),
                  'tokenType': 'Bearer',
                  'expiresIn': 900,
                  'account': accountJson(role),
                });
              case '/auth/me':
                return jsonResponse({'account': accountJson(role)});
              case '/doctor/list-appointments/829':
              case '/patient/731/appointments':
                return jsonResponse([row]);
              case '/visits/415':
                return jsonResponse({
                  'appointment': row,
                  'encounter': {
                    'finalizedAt': '2026-11-06T09:15:00+07:00',
                    'conclusion': 'Kết quả minh họa cho giao diện.',
                  },
                });
            }
            return jsonResponse({}, 404);
          },
        );
        addTearDown(auth.dispose);
        await auth.login('synthetic', 'synthetic-password');
        ApiService.configure(auth);
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData(
                colorScheme: ColorScheme.fromSeed(
                  seedColor: Colors.teal,
                  primary: Colors.teal,
                ),
                textTheme: GoogleFonts.beVietnamProTextTheme(),
              ),
              home: doctor
                  ? const DoctorScheduleScreen()
                  : const MedicalHistoryScreen(),
            ),
          ),
        );
        await tester.runAsync(() => GoogleFonts.pendingFonts());
        await tester.pumpAndSettle();
        expect(
          find.text(
            doctor ? 'Nguyễn Hoài An' : 'Kết quả minh họa cho giao diện.',
          ),
          findsOneWidget,
        );
        expect(find.text('Tái khám'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _capturePreview(
          tester,
          key,
          doctor
              ? 'doctor-lich-hen-720x1280.png'
              : 'patient-ket-qua-kham-720x1280.png',
        );
        await tester.pumpWidget(const SizedBox());
        await auth.logout();
      },
    );
  }

  for (final role in ['PATIENT', 'DOCTOR', 'ADMIN']) {
    testWidgets(
      'verified $role login routes correctly and logout destroys private navigation',
      (tester) async {
        tester.view.physicalSize = const Size(1000, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final auth = mockAuth(role: role);
        addTearDown(auth.dispose);
        await tester.pumpWidget(
          MyApp(
            auth: auth,
            adminWeb: role == 'ADMIN',
            roleHomeBuilder: (identity) => Center(
              child: Column(
                children: [
                  Text('verified-${identity.role.name}'),
                  Builder(
                    builder: (context) => TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => Scaffold(
                            body: Column(
                              children: [
                                const Text('private-detail'),
                                TextButton(
                                  onPressed: auth.logout,
                                  child: const Text('Logout detail'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      child: const Text('Open detail'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.runAsync(() => GoogleFonts.pendingFonts());
        await tester.pumpAndSettle();
        if (role != 'ADMIN') {
          await tester.tap(
            find.text(role == 'PATIENT' ? 'Bệnh nhân' : 'Bác sĩ'),
          );
          await tester.pumpAndSettle();
        }
        await tester.enterText(find.byType(TextField).first, 'synthetic-login');
        await tester.enterText(
          find.byType(TextField).last,
          'synthetic-password',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
        await tester.pumpAndSettle();
        expect(find.text('verified-${role.toLowerCase()}'), findsOneWidget);
        await tester.tap(find.text('Open detail'));
        await tester.pumpAndSettle();
        expect(find.text('private-detail'), findsOneWidget);
        await tester.tap(find.text('Logout detail'));
        await tester.pumpAndSettle();
        expect(
          role == 'ADMIN'
              ? find.byType(LoginScreen)
              : find.byType(RoleSelectionScreen),
          findsOneWidget,
        );
        expect(find.text('private-detail'), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          role == 'ADMIN'
              ? find.byType(LoginScreen)
              : find.byType(RoleSelectionScreen),
          findsOneWidget,
        );
        expect(auth.account, isNull);
        expect(await auth.store.read(), isNull);
      },
    );
  }

  testWidgets(
    'Doctor profile retries and discards data after logout and account switch',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final initial = Completer<http.Response>();
      final lateA = Completer<http.Response>();
      var doctorId = 829;
      var loadsA = 0;
      Map<String, dynamic> identity() => {
        ...accountJson('DOCTOR', id: 'synthetic-$doctorId'),
        'doctorId': doctorId,
      };
      Map<String, dynamic> profile(int id) => {
        'id': id,
        'name': id == 829 ? 'Bác sĩ DEMO Một' : 'Bác sĩ DEMO Hai',
        'specialty': id == 829 ? 'Nội tổng hợp' : 'Da liễu',
        'description': 'Giới thiệu tổng hợp $id',
        'dateOfBirth': id == 829 ? '1990-02-03' : null,
        'email': 'synthetic-$id@example.invalid',
        'gender': null,
      };
      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (request) async {
          switch (request.url.path) {
            case '/auth/login':
              doctorId = jsonDecode(request.body)['login'] == 'doctor-a'
                  ? 829
                  : 830;
              return jsonResponse({
                'accessToken': syntheticToken(
                  DateTime.now().add(const Duration(minutes: 15)),
                  nonce: doctorId,
                ),
                'tokenType': 'Bearer',
                'expiresIn': 900,
                'account': identity(),
              });
            case '/auth/me':
              return jsonResponse({'account': identity()});
            case '/doctor/pending-count':
              return jsonResponse({'count': 0});
            case '/doctor/clinic-shifts':
              return jsonResponse({'days': [], 'assignments': []});
            case '/doctor/profile/829':
              expect(doctorId, 829);
              expect(request.method, 'GET');
              expect(request.headers['authorization'], startsWith('Bearer '));
              return switch (++loadsA) {
                1 => jsonResponse(
                  profile(829),
                ), // Home also displays the profile.
                2 => initial.future,
                3 => jsonResponse(profile(829)),
                _ => lateA.future,
              };
            case '/doctor/profile/830':
              expect(doctorId, 830);
              expect(request.method, 'GET');
              return jsonResponse(profile(830));
            default:
              return jsonResponse([]);
          }
        },
      );
      addTearDown(auth.dispose);
      await tester.pumpWidget(MyApp(auth: auth));
      await tester.runAsync(() => GoogleFonts.pendingFonts());
      await tester.pumpAndSettle();
      Future<void> login(String account) async {
        await tester.tap(find.text('Bác sĩ'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, account);
        await tester.enterText(
          find.byType(TextField).last,
          'synthetic-password',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
        await tester.pumpAndSettle();
      }

      await login('doctor-a');
      expect(loadsA, 1);
      await tester.tap(find.text('Tôi'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      initial.complete(jsonResponse({}, 500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Bác sĩ Một'), findsOneWidget);
      expect(find.text('Thông tin chuyên môn công khai'), findsOneWidget);
      expect(find.text('Nội tổng hợp'), findsOneWidget);
      expect(find.text('Thông tin cá nhân'), findsOneWidget);
      expect(find.text('03/02/1990'), findsOneWidget);
      expect(find.text('synthetic-829@example.invalid'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.byTooltip('Làm mới hồ sơ bác sĩ'));
      await tester.pump();
      await tester.tap(find.text('Đăng xuất tài khoản'));
      await tester.pumpAndSettle();
      expect(find.byType(RoleSelectionScreen), findsOneWidget);
      await login('doctor-b');
      await tester.tap(find.text('Tôi'));
      await tester.pumpAndSettle();
      lateA.complete(jsonResponse(profile(829)));
      await tester.pumpAndSettle();
      expect(find.text('Bác sĩ Hai'), findsOneWidget);
      expect(find.text('Da liễu'), findsOneWidget);
      expect(find.text('synthetic-830@example.invalid'), findsOneWidget);
      expect(find.text('Bác sĩ Một'), findsNothing);
      expect(find.text('synthetic-829@example.invalid'), findsNothing);
      final logout = find.text('Đăng xuất tài khoản');
      await tester.ensureVisible(logout);
      await tester.pumpAndSettle();
      await tester.tap(logout);
      await tester.pumpAndSettle();
      expect(find.byType(RoleSelectionScreen), findsOneWidget);
      expect(await auth.store.read(), isNull);
    },
  );

  for (final status in [401, 500]) {
    testWidgets('login HTTP $status shows useful error and stays anonymous', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = mockAuth(handler: (_) async => jsonResponse({}, status));
      addTearDown(auth.dispose);
      await tester.pumpWidget(MyApp(auth: auth));
      await tester.runAsync(() => GoogleFonts.pendingFonts());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bệnh nhân'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'synthetic');
      await tester.enterText(find.byType(TextField).last, 'synthetic-password');
      await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          status == 401
              ? 'Thông tin đăng nhập không đúng.'
              : 'Máy chủ chưa xử lý được yêu cầu. Vui lòng thử lại.',
        ),
        findsOneWidget,
      );
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(auth.hasSession, false);
    });
  }
  testWidgets(
    'restoration network error offers retry without treating token as expired',
    (tester) async {
      final store = MemoryTokenStore();
      final token = syntheticToken(
        DateTime.now().add(const Duration(minutes: 10)),
      );
      await store.write(token);
      var fail = true;
      final auth = mockAuth(
        store: store,
        handler: (request) async {
          if (fail) throw http.ClientException('synthetic network failure');
          if (request.url.path == '/admin/summary') {
            return jsonResponse({
              'date': '2026-11-06',
              'doctors': 0,
              'patients': 0,
              'appointments': 0,
              'statuses': [],
            });
          }
          return jsonResponse({'account': accountJson('ADMIN')});
        },
      );
      addTearDown(auth.dispose);
      await tester.pumpWidget(MyApp(auth: auth, adminWeb: true));
      await tester.pumpAndSettle();
      expect(find.text('Thử lại'), findsOneWidget);
      expect(await store.read(), token);
      fail = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminMainScreen), findsOneWidget);
      await auth.logout();
      await tester.pumpAndSettle();
    },
  );
  testWidgets('PDF receives bytes and passes them to saver without a URL', (
    tester,
  ) async {
    Uint8List? saved;
    final bytes = Uint8List.fromList('%PDF-synthetic'.codeUnits);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PdfDownloadButton(
            appointmentId: 952,
            load: (id) async {
              expect(id, 952);
              return bytes;
            },
            render: (_) => const Text('PDF pages'),
            save: (id, data) async {
              saved = data;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Xem phiếu PDF'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(find.text('PDF pages'), findsOneWidget);
    await tester.tap(find.text('Lưu PDF vào thiết bị'));
    await tester.pumpAndSettle();
    expect(saved, same(bytes));
    expect(find.text('PDF pages'), findsOneWidget);
  });
  testWidgets('PDF permission error is visible and does not invoke saver', (
    tester,
  ) async {
    var saved = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PdfDownloadButton(
            appointmentId: 952,
            load: (_) async => throw const ApiFailure(
              ApiFailureKind.forbidden,
              'Bạn không có quyền thực hiện thao tác này.',
              403,
            ),
            save: (_, _) async {
              saved = true;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Xem phiếu PDF'));
    await tester.pumpAndSettle();
    expect(
      find.text('Bạn không có quyền thực hiện thao tác này.'),
      findsOneWidget,
    );
    expect(saved, false);
  });
  testWidgets('patient tabs use their own headers', (tester) async {
    debugNetworkImageHttpClientProvider = () => _ImageClient();
    addTearDown(() => debugNetworkImageHttpClientProvider = null);
    final auth = mockAuth(
      handler: (r) async {
        if (r.url.path == '/auth/login')
          return jsonResponse({
            'accessToken': syntheticToken(
              DateTime.now().add(const Duration(minutes: 15)),
            ),
            'tokenType': 'Bearer',
            'expiresIn': 900,
            'account': accountJson('PATIENT'),
          });
        if (r.url.path == '/auth/me')
          return jsonResponse({'account': accountJson('PATIENT')});
        if (r.url.path == '/patient/731')
          return jsonResponse({
            'id': 731,
            'name': 'Bệnh Nhân Tổng Hợp',
            'birthDate': '2000-01-02',
            'gender': 'other',
            'hasBhyt': null,
          });
        if (r.url.path == '/ai/capabilities') {
          return jsonResponse({
            'symptomSummary': {'mode': 'MOCK'},
          });
        }
        return jsonResponse([]);
      },
    );
    await auth.login('synthetic', 'synthetic-password');
    await tester.pumpWidget(MyApp(auth: auth));
    await tester.pumpAndSettle();
    expect(find.text('Bệnh nhân'), findsNothing);
    expect(find.text('MedAI'), findsOneWidget);
    await tester.tap(find.text('Tôi'));
    await tester.pumpAndSettle();
    expect(find.text('Bệnh nhân'), findsNothing);
    expect(find.text('Hồ sơ cá nhân'), findsOneWidget);
    expect(find.byTooltip('Chỉnh sửa hồ sơ'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('profile-logout')),
      250,
    );
    expect(find.byIcon(Icons.logout), findsOneWidget);
    await tester.tap(find.text('Trợ lý AI'));
    await tester.pumpAndSettle();
    expect(find.text('Bệnh nhân'), findsNothing);
    expect(find.text('Bạn muốn khám về vấn đề gì?'), findsOneWidget);
    await tester.tap(find.text('Bệnh da liễu').first);
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('booking-chat-input'));
    await tester.enterText(field, 'Ngứa da');
    addTearDown(tester.view.resetViewInsets);
    tester.view.viewInsets = FakeViewPadding(
      bottom: 255 * tester.view.devicePixelRatio,
    );
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Vùng da nào?'), findsOneWidget);
    expect(
      tester.getBottomLeft(field).dy,
      lessThanOrEqualTo(
        (tester.view.physicalSize.height - tester.view.viewInsets.bottom) /
            tester.view.devicePixelRatio,
      ),
    );
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('Ngứa da'), findsOneWidget);
    await tester.tap(find.text('Lịch hẹn'));
    await tester.pumpAndSettle();
    expect(find.text('Bệnh nhân'), findsNothing);
    expect(find.text('Theo dõi và quản lý các lượt khám.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await auth.logout();
    auth.dispose();
    debugNetworkImageHttpClientProvider = null;
    expect(tester.takeException(), isNull);
  });
}

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAACXBIWXMAAAPoAAAD6AG1e1JrAAAAEUlEQVQImWMQXPUfjhiI4wAAv7IboWGKr+QAAAAASUVORK5CYII=',
);

class _ImageClient extends Fake implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _ImageRequest();
}

class _ImageRequest extends Fake implements HttpClientRequest {
  @override
  HttpHeaders get headers => _ImageHeaders();
  @override
  Future<HttpClientResponse> close() async => _ImageResponse();
}

class _ImageHeaders extends Fake implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
}

class _ImageResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  int get statusCode => 200;
  @override
  int get contentLength => _pixel.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(_pixel).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
