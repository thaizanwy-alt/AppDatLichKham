import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/models/doctor_model.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/auth_service.dart';
import 'package:frontend/views/patient/doctor_detail_screen.dart';
import 'package:frontend/views/patient/widgets/featured_doctors.dart';
import 'package:frontend/views/patient/widgets/doctor_public_avatar.dart';
import 'package:frontend/widgets/booking_form.dart';
import 'package:frontend/widgets/booking_selector.dart';
import 'auth_test_support.dart';
import 'patient_home_test.dart' show publicDoctors, homeAvailability;

Future<AuthService> setup({
  bool Function()? fail,
  bool empty = false,
  bool inactive = false,
  bool noFree = false,
  bool varied = false,
  Completer<void>? wait,
  List<String>? mutations,
}) async {
  final auth = mockAuth(
    handler: (r) async {
      if (r.url.path == '/auth/login')
        return jsonResponse({
          'accessToken': syntheticToken(
            DateTime.now().add(const Duration(minutes: 15)),
          ),
          'expiresIn': 900,
          'tokenType': 'Bearer',
          'account': accountJson('PATIENT'),
        });
      if (r.url.path == '/auth/me')
        return jsonResponse({'account': accountJson('PATIENT')});
      if (r.method != 'GET') mutations?.add(r.url.path);
      if (r.url.path == '/doctor/list') {
        if (wait != null) await wait.future;
        if (fail?.call() == true) return jsonResponse({}, 500);
        return jsonResponse(
          empty
              ? []
              : publicDoctors()
                    .map(
                      (d) => {
                        ...d,
                        if (varied && d['id'] == 22) ...{
                          'name': 'Đỗ Thùy An',
                          'specialty': 'Da liễu',
                        },
                        'experience': d['id'] == 22 ? 8 : 0,
                        'description': d['id'] == 22
                            ? 'Giới thiệu chuyên môn DEMO tổng hợp.'
                            : '',
                        'avatar': 'https://example.invalid/photo.jpg',
                      },
                    )
                    .toList(),
        );
      }
      if (r.url.path == '/patient/availability') {
        final data = homeAvailability(r.url.queryParameters['date']!);
        for (final d in data['doctors'] as List) {
          d['active'] = !(inactive && d['id'] == 22);
          if (noFree) {
            for (final s in d['slots'] as List) {
              s['status'] = 'no_shift';
            }
          }
        }
        return jsonResponse(data);
      }
      if (RegExp(r'^/doctor/\d+/credentials$').hasMatch(r.url.path)) {
        return jsonResponse([]);
      }
      throw StateError('Unexpected route ${r.method} ${r.url.path}');
    },
  );
  await auth.login('synthetic', 'synthetic-password');
  ApiService.configure(auth);
  return auth;
}

Future<void> done(WidgetTester t, AuthService auth) async {
  await t.pumpWidget(const SizedBox());
  auth.dispose();
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'preferred doctor without slots is explained and no slot is invented',
    (t) async {
      final auth = await setup(noFree: true);
      await t.pumpWidget(
        const MaterialApp(
          home: BookingSelector(preferredDoctorId: 22, onlyActiveDoctors: true),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('không còn giờ phù hợp'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.byKey(const ValueKey('confirm-slot')))
            .onPressed,
        null,
      );
      expect(find.byKey(const ValueKey('selection-summary')), findsNothing);
      expect(find.byKey(const ValueKey('doctor-22')), findsOneWidget);
      await done(t, auth);
    },
  );
  testWidgets('non-demo avatar load failure uses the shared default', (
    t,
  ) async {
    final d = Doctor.fromJson({
      ...publicDoctors().first,
      'name': 'Bác sĩ hiển thị',
      'avatar': 'https://example.invalid/missing.png',
    });
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DoctorPublicAvatar(doctor: d)),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.person_outline), findsOneWidget);
    expect(t.takeException(), null);
    await t.pumpWidget(const SizedBox());
  });
  test('zero/default experience is not a claimed qualification', () {
    final base = publicDoctors().first;
    expect(Doctor.fromJson({...base, 'experience': 0}).experienceLabel, null);
    expect(Doctor.fromJson({...base, 'experience': -1}).experienceLabel, null);
    expect(
      Doctor.fromJson({...base, 'experience': 8}).experienceLabel,
      '8 năm kinh nghiệm',
    );
  });
  testWidgets('directory loading, error retry and explicit actions', (t) async {
    var fail = true;
    final auth = await setup(fail: () => fail);
    await t.pumpWidget(const MaterialApp(home: DoctorDirectoryScreen()));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.text('Thử lại'), findsOneWidget);
    fail = false;
    await tap(t, find.text('Thử lại'));
    expect(find.byKey(const ValueKey('doctor-detail-11')), findsOneWidget);
    await tap(t, find.byKey(const ValueKey('doctor-detail-22')));
    expect(find.text('Mã bác sĩ BS-22'), findsOneWidget);
    expect(find.text('8 năm kinh nghiệm'), findsOneWidget);
    expect(find.text('Giới thiệu chuyên môn DEMO tổng hợp.'), findsOneWidget);
    expect(find.textContaining('Nguyễn Trần ABC'), findsNothing);
    final appbar = t.widget<AppBar>(find.byType(AppBar).last);
    expect(appbar.systemOverlayStyle?.statusBarIconBrightness, Brightness.dark);
    expect(
      find.byKey(const ValueKey('detail-book-22')).hitTestable(),
      findsOneWidget,
    );
    await done(t, auth);
  });
  testWidgets('Vietnamese name and specialty filters intersect and clear', (
    t,
  ) async {
    final auth = await setup(varied: true);
    await t.pumpWidget(const MaterialApp(home: DoctorDirectoryScreen()));
    await t.pumpAndSettle();
    for (final name in ['ĐỖ THÙY', 'do  thuy']) {
      await t.enterText(find.byType(TextField), name);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('doctor-detail-22')), findsOneWidget);
      expect(find.byKey(const ValueKey('doctor-detail-11')), findsNothing);
    }
    await tap(t, find.byType(DropdownButton<String>));
    await tap(t, find.text('Khám tổng hợp').last);
    expect(find.text('Không có bác sĩ khớp bộ lọc.'), findsOneWidget);
    await tap(t, find.byTooltip('Xóa từ khóa'));
    expect(find.byKey(const ValueKey('doctor-detail-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('doctor-detail-22')), findsNothing);
    await done(t, auth);
  });
  testWidgets('directory empty does not offer fabricated doctors', (t) async {
    final auth = await setup(empty: true);
    await t.pumpWidget(const MaterialApp(home: DoctorDirectoryScreen()));
    await t.pumpAndSettle();
    expect(find.text('Chưa có thông tin bác sĩ.'), findsOneWidget);
    expect(find.text('Đặt lịch'), findsNothing);
    await done(t, auth);
  });
  for (final id in [999, 22]) {
    testWidgets('missing/inactive doctor $id has no enabled booking', (
      t,
    ) async {
      final auth = await setup(inactive: true);
      await t.pumpWidget(MaterialApp(home: DoctorDetailScreen(doctorId: id)));
      await t.pumpAndSettle();
      expect(find.textContaining('đã ngừng hoạt động'), findsOneWidget);
      final button = t.widget<FilledButton>(
        find.byKey(ValueKey('detail-book-$id')),
      );
      expect(button.onPressed, null);
      await done(t, auth);
    });
  }
  testWidgets('detail exact ID, missing content and DEMO avatar fallback', (
    t,
  ) async {
    final auth = await setup();
    await t.pumpWidget(
      const MaterialApp(home: DoctorDetailScreen(doctorId: 11)),
    );
    await t.pumpAndSettle();
    expect(find.text('Mã bác sĩ BS-11'), findsOneWidget);
    expect(
      find.text('Thông tin giới thiệu và quá trình chuyên môn chưa cập nhật.'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.person_outline), findsWidgets);
    expect(find.byType(DoctorPublicAvatar), findsOneWidget);
    expect(find.textContaining('năm kinh nghiệm'), findsNothing);
    await t.pumpWidget(
      const MaterialApp(home: DoctorDetailScreen(doctorId: 22)),
    );
    await t.pumpAndSettle();
    expect(find.text('Mã bác sĩ BS-22'), findsOneWidget);
    expect(find.text('Mã bác sĩ BS-11'), findsNothing);
    await done(t, auth);
  });
  testWidgets(
    'directory booking preserves exact doctor through picker and form without creating',
    (t) async {
      final mutations = <String>[];
      final auth = await setup(mutations: mutations);
      await t.pumpWidget(const MaterialApp(home: DoctorDirectoryScreen()));
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('doctor-book-22')));
      expect(
        t.widget<BookingForm>(find.byType(BookingForm)).preferredDoctorId,
        22,
      );
      await tap(t, find.byKey(const ValueKey('booking-selector')));
      expect(
        t
            .widget<BookingSelector>(find.byType(BookingSelector))
            .preferredDoctorId,
        22,
      );
      expect(
        t
            .widget<FilledButton>(find.byKey(const ValueKey('confirm-slot')))
            .onPressed,
        null,
      );
      expect(find.byKey(const ValueKey('selection-summary')), findsNothing);
      await tap(t, find.byKey(const ValueKey('slot-22-08:00')));
      await tap(t, find.byKey(const ValueKey('confirm-slot')));
      expect(find.byType(BookingForm), findsOneWidget);
      expect(find.text('Bác sĩ 2'), findsOneWidget);
      expect(find.textContaining('08:00–08:15'), findsOneWidget);
      expect(mutations, isEmpty);
      await done(t, auth);
    },
  );
  testWidgets('detail transient error retry and late callback after dispose', (
    t,
  ) async {
    var fail = true;
    final auth = await setup(fail: () => fail);
    await t.pumpWidget(
      const MaterialApp(home: DoctorDetailScreen(doctorId: 22)),
    );
    await t.pumpAndSettle();
    fail = false;
    await tap(t, find.text('Thử lại'));
    expect(find.text('Mã bác sĩ BS-22'), findsOneWidget);
    await done(t, auth);
    final wait = Completer<void>();
    final next = await setup(wait: wait);
    await t.pumpWidget(
      const MaterialApp(home: DoctorDetailScreen(doctorId: 11)),
    );
    await t.pump();
    await t.pumpWidget(const SizedBox());
    wait.complete();
    await t.pumpAndSettle();
    expect(t.takeException(), null);
    next.dispose();
  });
  for (final font in [1.0, 2.0]) {
    testWidgets('directory/detail viewport render font $font', (t) async {
      t.view.physicalSize = Size(font == 1 ? 720 : 640, 1280);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.runAsync(() async {
        for (final pair in [
          (
            'DoctorRender',
            '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
          ),
          (
            'MaterialIcons',
            '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
          ),
        ]) {
          final f = File(pair.$2);
          if (await f.exists()) {
            final loader = FontLoader(pair.$1);
            loader.addFont(
              f.readAsBytes().then((b) => ByteData.sublistView(b)),
            );
            await loader.load();
          }
        }
      });
      final auth = await setup();
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              useMaterial3: true,
              colorSchemeSeed: Colors.teal,
              fontFamily: 'DoctorRender',
            ),
            builder: (c, w) => MediaQuery(
              data: MediaQuery.of(c).copyWith(
                textScaler: TextScaler.linear(font),
                padding: const EdgeInsets.only(top: 24, bottom: 24),
              ),
              child: w!,
            ),
            home: const DoctorDirectoryScreen(),
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> save(String name) async {
        expect(t.takeException(), null);
        await t.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory(
            'build/renders',
          );
          await dir.create(recursive: true);
          await File(
            '${dir.path}/$name-$font.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      await save('directory');
      await tap(t, find.byKey(const ValueKey('doctor-detail-22')));
      await save('detail');
      expect(
        find.byKey(const ValueKey('detail-book-22')).hitTestable(),
        findsOneWidget,
      );
      await t.drag(find.byType(ListView), const Offset(0, -500));
      await t.pumpAndSettle();
      expect(t.takeException(), null);
      expect(
        find.byKey(const ValueKey('detail-book-22')).hitTestable(),
        findsOneWidget,
      );
      await done(t, auth);
    });
  }
}
