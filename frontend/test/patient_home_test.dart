import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/models/doctor_model.dart';
import 'package:frontend/models/booking_availability.dart';
import 'package:frontend/models/booking_time.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/auth_service.dart';
import 'package:frontend/views/patient/patient_home_screen.dart';
import 'package:frontend/views/patient/main_screen.dart';
import 'package:frontend/views/patient/doctor_detail_screen.dart';
import 'package:frontend/views/patient/medical_history_screen.dart';
import 'package:frontend/views/patient/widgets/banner_slider.dart';
import 'package:frontend/widgets/booking_form.dart';
import 'package:frontend/widgets/booking_selector.dart';
import 'package:frontend/widgets/notifications_screen.dart';
import 'auth_test_support.dart';

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAACXBIWXMAAAPoAAAD6AG1e1JrAAAAEUlEQVQImWMQXPUfjhiI4wAAv7IboWGKr+QAAAAASUVORK5CYII=',
);
List<Map<String, dynamic>> publicDoctors() => [
  for (final id in [11, 22, 33, 44, 55])
    {
      'id': id,
      'name': 'Bác sĩ DEMO ${id ~/ 11} (abcdef1234)',
      'specialty': 'Khám tổng hợp — dữ liệu tổng hợp',
      'description': '',
      'avatar': '',
    },
];
Map<String, dynamic> homeAvailability(String day) => {
  'date': day,
  'slotMinutes': 15,
  'periods': [
    {'id': 'morning', 'label': 'Sáng', 'start': '08:00', 'end': '12:00'},
    {'id': 'afternoon', 'label': 'Chiều', 'start': '13:00', 'end': '17:00'},
  ],
  'doctors': [
    for (final d in publicDoctors())
      {
        ...d,
        'active': true,
        'slots': [
          {'time': '08:00', 'status': 'free'},
        ],
      },
  ],
};
List<Map<String, dynamic>> homeAppointments() {
  final vn = clinicNow();
  final date = bookingDate(DateTime(vn.year, vn.month, vn.day + 1));
  return [
    for (final pair in [(500, -2), (501, -1), (504, 2), (502, 0), (503, 1)])
      {
        'id': pair.$1,
        'doctorId': 22,
        'doctorName': 'Bác sĩ DEMO 2 (abcdef1234)',
        'apTime': '${date}T${pair.$1 == 503 ? '09:00' : '08:00'}:00+07:00',
        'confirmCondition': pair.$2,
      },
    {
      'id': 499,
      'doctorId': 22,
      'doctorName': 'Past',
      'apTime': '2020-01-01T08:00:00+07:00',
      'confirmCondition': 1,
    },
  ];
}

Future<AuthService> configure({
  bool Function()? failDoctors,
  bool empty = false,
  Future<Map<String, dynamic>>? profileWait,
}) async {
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
        return jsonResponse(
          profileWait != null
              ? await profileWait
              : {
                  'id': 731,
                  'name': 'Bệnh nhân DEMO',
                  'avatar': '',
                  'bookingReadiness': {'complete': true, 'fields': []},
                },
        );
      if (r.url.path == '/patient/731/appointments') {
        expect(r.headers['Authorization'], startsWith('Bearer '));
        return jsonResponse(empty ? [] : homeAppointments());
      }
      if (r.url.path == '/doctor/list') {
        if (failDoctors?.call() == true) return jsonResponse({}, 500);
        return jsonResponse(publicDoctors());
      }
      if (r.url.path == '/patient/availability')
        return jsonResponse(homeAvailability(r.url.queryParameters['date']!));
      if (r.url.path == '/notifications') return jsonResponse([]);
      if (r.url.path.startsWith('/visits/'))
        return jsonResponse({
          'appointment': homeAppointments().firstWhere((a) => a['id'] == 502),
          'encounter': null,
          'history': [],
          'recommendations': [],
          'followupAppointments': [],
        });
      if (RegExp(r'^/doctor/\d+/credentials$').hasMatch(r.url.path)) {
        return jsonResponse({}, 503);
      }
      throw StateError('Unexpected route ${r.method} ${r.url.path}');
    },
  );
  await auth.login('synthetic', 'synthetic-password');
  ApiService.configure(auth);
  return auth;
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> clean(WidgetTester t, AuthService auth) async {
  await t.pumpWidget(const SizedBox());
  await auth.logout();
  auth.dispose();
}

void main() {
  test('public Doctor labels remove only demo markers, not real names', () {
    final d = Doctor.fromJson(publicDoctors()[0]);
    expect(d.displayName, 'Bác sĩ 1');
    expect(d.displaySpecialty, 'Khám tổng hợp');
    expect(d.isDemo, true);
    expect(doctorDisplayName('Demosthenes', 7), 'Demosthenes');
    expect(doctorDisplayName('Nguyễn Minh An (DEMO)', 1), 'Nguyễn Minh An');
  });
  homeTest(
    'carousel keeps 4s/800ms, manual swipe, pauses active/lifecycle and disposes timer',
    (t) async {
      late StateSetter rebuild;
      var active = true;
      var tapped = -1;
      await t.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (c, set) {
              rebuild = set;
              return Scaffold(
                body: BannerSlider(
                  active: active,
                  onSelected: (i) => tapped = i,
                  imageProvider: (_) => MemoryImage(_pixel),
                ),
              );
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      double page() => t
          .widget<PageView>(find.byKey(const ValueKey('home-carousel')))
          .controller!
          .page!;
      expect(page(), 0);
      await t.pump(const Duration(seconds: 4));
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      expect(page(), 1);
      await t.drag(
        find.byKey(const ValueKey('home-carousel')),
        const Offset(-600, 0),
      );
      await t.pumpAndSettle();
      expect(page(), 2);
      await t.tap(find.byKey(const ValueKey('banner-2')));
      expect(tapped, 2);
      rebuild(() => active = false);
      await t.pump();
      await t.pump(const Duration(seconds: 12));
      expect(page(), 2);
      rebuild(() => active = true);
      await t.pump();
      await t.pump(const Duration(seconds: 4));
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      expect(page(), 0);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(const Duration(seconds: 12));
      expect(page(), 0);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(const Duration(seconds: 4));
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      expect(page(), 1);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 8));
      expect(t.takeException(), null);
    },
  );
  homeTest(
    'carousel does not animate behind a pushed route; all banner destinations are explicit',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => Scaffold(
              body: BannerSlider(
                imageProvider: (_) => MemoryImage(_pixel),
                onSelected: (i) => Navigator.push(
                  c,
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(),
                      body: Text('Destination $i'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final controller = t
          .widget<PageView>(find.byKey(const ValueKey('home-carousel')))
          .controller!;
      await t.tap(find.byKey(const ValueKey('banner-0')));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 8));
      expect(controller.page, 0);
      expect(find.text('Destination 0'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 4));
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      expect(controller.page, 1);
      await t.pumpWidget(const SizedBox());
    },
  );
  homeTest('home scroll viewport stays below the system status bar', (t) async {
    final auth = await configure();
    t.view.padding = const FakeViewPadding(top: 72);
    addTearDown(t.view.resetPadding);
    await t.pumpWidget(const MaterialApp(home: PatientHomeScreen()));
    await t.pumpAndSettle();
    final scroll = find.byType(SingleChildScrollView).first;
    final inset = 72 / t.view.devicePixelRatio;
    expect(t.getTopLeft(scroll).dy, inset);
    await t.drag(scroll, const Offset(0, -350));
    await t.pumpAndSettle();
    expect(t.getTopLeft(scroll).dy, inset);
    await clean(t, auth);
  });
  homeTest('home opens clinic details, shared booking, bell and own history', (
    t,
  ) async {
    final auth = await configure();
    await t.pumpWidget(const MaterialApp(home: PatientHomeScreen()));
    await t.pumpAndSettle();
    expect(find.text('MedAI'), findsOneWidget);
    expect(find.text('Phòng khám MedAI'), findsOneWidget);
    expect(find.byKey(const ValueKey('upcoming-502')), findsNothing);
    await tap(t, find.text('Xem phòng khám ›'));
    expect(find.text('Thông tin minh họa cho bản demo.'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.textContaining('abcdef1234'), findsNothing);
    expect(find.byIcon(Icons.star), findsNothing);
    await tap(t, find.byTooltip('Thông báo'));
    expect(find.byType(NotificationsScreen), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await tap(t, find.byKey(const ValueKey('home-book')));
    expect(find.byType(BookingForm), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await tap(t, find.text('Kết quả khám'));
    expect(find.byType(MedicalHistoryScreen), findsOneWidget);
    await clean(t, auth);
  });
  homeTest(
    'Doctor card ID resolves matching public details and prefills same Doctor in shared picker',
    (t) async {
      final auth = await configure();
      await t.pumpWidget(const MaterialApp(home: PatientHomeScreen()));
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('public-doctor-22')));
      expect(
        t.widget<DoctorDetailScreen>(find.byType(DoctorDetailScreen)).doctorId,
        22,
      );
      expect(find.text('Mã bác sĩ BS-22'), findsOneWidget);
      expect(find.textContaining('Nguyễn Trần ABC'), findsNothing);
      await tap(t, find.text('Đặt lịch với bác sĩ này'));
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
      await clean(t, auth);
    },
  );
  homeTest(
    'empty and error/retry do not remove carousel or replace valid profile with mock data',
    (t) async {
      var fail = true;
      final auth = await configure(failDoctors: () => fail, empty: true);
      await t.pumpWidget(const MaterialApp(home: PatientHomeScreen()));
      await t.pumpAndSettle();
      expect(find.byType(BannerSlider), findsOneWidget);
      expect(find.text('Bệnh nhân DEMO'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      fail = false;
      await tap(t, find.text('Thử lại'));
      expect(find.text('Phòng khám MedAI'), findsOneWidget);
      expect(find.byType(BannerSlider), findsOneWidget);
      await tap(t, find.text('Xem tất cả'));
      expect(find.byKey(const ValueKey('public-doctor-55')), findsOneWidget);
      await clean(t, auth);
    },
  );
  homeTest(
    'each retained home banner opens the real route and refresh preserves carousel page',
    (t) async {
      final auth = await configure();
      await t.pumpWidget(const MaterialApp(home: PatientHomeScreen()));
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('banner-0')));
      expect(find.byType(BookingForm), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.drag(
        find.byKey(const ValueKey('home-carousel')),
        const Offset(-600, 0),
      );
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('banner-1')));
      expect(find.text('Bác sĩ phòng khám'), findsWidgets);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(
        t
            .widget<PageView>(find.byKey(const ValueKey('home-carousel')))
            .controller!
            .page,
        1,
      );
      await t.drag(
        find.byKey(const ValueKey('home-carousel')),
        const Offset(-600, 0),
      );
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('banner-2')));
      expect(find.byType(MedicalHistoryScreen), findsOneWidget);
      await clean(t, auth);
    },
  );
  homeTest('late home profile callback after disposal is ignored', (t) async {
    final pending = Completer<Map<String, dynamic>>();
    final auth = await configure(profileWait: pending.future);
    await t.pumpWidget(const MaterialApp(home: PatientHomeScreen()));
    await t.pump();
    await t.pumpWidget(const SizedBox());
    pending.complete({'id': 731, 'name': 'Late synthetic profile'});
    await t.pumpAndSettle();
    expect(find.text('Late synthetic profile'), findsNothing);
    expect(t.takeException(), null);
    await clean(t, auth);
  });
  for (final spec in [
    (const Size(720, 1280), 2.0, 1.0),
    (const Size(640, 1280), 2.0, 2.0),
  ]) {
    homeTest('home render viewport ${spec.$1} font ${spec.$3}', (t) async {
      t.view.physicalSize = spec.$1;
      t.view.devicePixelRatio = spec.$2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.runAsync(() async {
        for (final pair in [
          ('HomeRender', 'roboto-regular.ttf'),
          ('MaterialIcons', 'materialicons-regular.otf'),
        ]) {
          final f = File(
            '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/${pair.$2}',
          );
          if (f.existsSync()) {
            final loader = FontLoader(pair.$1);
            loader.addFont(
              f.readAsBytes().then((b) => ByteData.sublistView(b)),
            );
            await loader.load();
          }
        }
      });
      final auth = await configure();
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              useMaterial3: true,
              colorSchemeSeed: Colors.teal,
              fontFamily: 'HomeRender',
            ),
            builder: (c, w) => MediaQuery(
              data: MediaQuery.of(c).copyWith(
                textScaler: TextScaler.linear(spec.$3),
                padding: const EdgeInsets.only(top: 24, bottom: 24),
              ),
              child: w!,
            ),
            home: const MainScreen(),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), null);
      await t.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final folder = Directory(
          'build/renders',
        );
        await folder.create(recursive: true);
        await File(
          '${folder.path}/home-${(spec.$1.width / spec.$2).round()}-${spec.$3}.png',
        ).writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
      await tap(t, find.byKey(const ValueKey('home-book')));
      expect(find.byType(BookingForm), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, find.text('Xem tất cả'));
      expect(find.text('Bác sĩ phòng khám'), findsWidgets);
      expect(t.takeException(), null);
      await clean(t, auth);
    });
  }
}

class _PhotoClient extends Fake implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    final ids = [
      '1638202993928-7267aad84c31',
      '1579684385127-1ef15d508118',
      '1519494026892-80bbd2d6fd0d',
    ];
    final index = ids.indexWhere((s) => url.path.contains(s));
    final f = File(
      'build/preview-images/banner-$index.jpg',
    );
    return _PhotoRequest(
      index >= 0 && f.existsSync() ? f.readAsBytesSync() : _pixel,
    );
  }
}

class _PhotoRequest extends Fake implements HttpClientRequest {
  final List<int> bytes;
  _PhotoRequest(this.bytes);
  @override
  HttpHeaders get headers => _PhotoHeaders();
  @override
  Future<HttpClientResponse> close() async => _PhotoResponse(bytes);
}

class _PhotoHeaders extends Fake implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
}

class _PhotoResponse extends Stream<List<int>> implements HttpClientResponse {
  final List<int> bytes;
  _PhotoResponse(this.bytes);
  @override
  int get statusCode => 200;
  @override
  int get contentLength => bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void homeTest(String name, Future<void> Function(WidgetTester) run) {
  testWidgets(name, (tester) async {
    debugNetworkImageHttpClientProvider = () => _PhotoClient();
    try {
      await run(tester);
    } finally {
      await tester.pumpWidget(const SizedBox());
      debugNetworkImageHttpClientProvider = null;
    }
  });
}
