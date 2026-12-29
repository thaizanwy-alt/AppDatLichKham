import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/auth_service.dart';
import 'package:frontend/services/patient_notification_count.dart';
import 'package:frontend/widgets/notifications_screen.dart';
import 'package:frontend/widgets/followup_screens.dart';
import 'package:frontend/widgets/booking_form.dart';
import 'package:frontend/widgets/visit_detail_screen.dart';
import 'auth_test_support.dart';

List<Map<String, dynamic>> notices() => [
  for (final pair in [
    (5, 'FOLLOWUP_PROPOSED'),
    (4, 'FOLLOWUP_PROPOSED'),
    (3, 'RESULT_AVAILABLE'),
    (2, 'REJECTED'),
    (1, 'CONFIRMED'),
  ])
    {
      'id': pair.$1,
      'type': pair.$2,
      'appointmentId': 19,
      'doctorId': 11,
      'doctorName': 'Bác sĩ DEMO 1 (abcdef1234)',
      'createdAt': '2026-10-27T01:00:00Z',
      'readAt': null,
      if (pair.$2 == 'FOLLOWUP_PROPOSED') 'recommendationId': 8,
      if (pair.$2 == 'FOLLOWUP_PROPOSED')
        'recommendationRevision': pair.$1 == 5 ? 1 : 0,
      if (pair.$2 == 'REJECTED')
        'reason': 'Lý do từ chối tổng hợp thật từ event',
    },
];

class Demo {
  late AuthService auth;
  List<Map<String, dynamic>> items = notices();
  final List<String> calls = [];
  final List<Map<String, String>> queries = [];
  bool fail = false, missing = false;
  int countCalls = 0, patient = 731;
  Future<void> init() async {
    auth = mockAuth(
      handler: (r) async {
        calls.add('${r.method} ${r.url.path}');
        final account = {
          ...accountJson('PATIENT'),
          'patientId': patient,
          'id': 'synthetic-$patient',
        };
        if (r.url.path == '/auth/login')
          return jsonResponse({
            'accessToken': syntheticToken(
              DateTime.now().add(const Duration(minutes: 15)),
            ),
            'tokenType': 'Bearer',
            'expiresIn': 900,
            'account': account,
          });
        if (r.url.path == '/auth/me') return jsonResponse({'account': account});
        if (r.url.path == '/notifications/unread-count') {
          countCalls++;
          return jsonResponse({
            'count': items.where((n) => n['readAt'] == null).length,
          });
        }
        if (r.url.path == '/notifications/read-all') {
          for (final n in items) {
            n['readAt'] ??= '2026-10-27T02:00:00Z';
          }
          return jsonResponse({'updatedCount': 5});
        }
        if (r.url.path.endsWith('/read')) {
          final id = int.parse(r.url.path.split('/')[2]);
          final n = items.singleWhere((n) => n['id'] == id);
          n['readAt'] ??= '2026-10-27T02:00:00Z';
          return jsonResponse({'id': id, 'readAt': n['readAt']});
        }
        if (r.url.path == '/notifications') {
          if (fail) return jsonResponse({}, 500);
          queries.add(Map<String, String>.from(r.url.queryParameters));
          final before = int.tryParse(r.url.queryParameters['beforeId'] ?? '');
          final rows = items
              .where(
                (n) =>
                    (before == null || n['id'] < before) &&
                    (r.url.queryParameters['unread'] != 'true' ||
                        n['readAt'] == null),
              )
              .take(30)
              .toList();
          return jsonResponse(rows);
        }
        if (r.url.path == '/followups/8')
          return missing
              ? jsonResponse({}, 404)
              : jsonResponse({
                  'id': 8,
                  'sourceAppointmentId': 19,
                  'doctorId': 11,
                  'fromDate': '2026-10-28',
                  'toDate': '2026-10-30',
                  'advice': 'Lời dặn tái khám tổng hợp đã cập nhật',
                  'appointments': [],
                });
        if (r.url.path == '/visits/19')
          return jsonResponse({
            'appointment': {
              'id': 19,
              'doctorId': 11,
              'doctorName': 'Bác sĩ DEMO 1',
              'apTime': '2026-10-28T08:00:00+07:00',
              'confirmCondition': 2,
            },
            'encounter': {
              'finalizedAt': '2026-10-27T01:00:00Z',
              'observations': 'Tổng hợp',
              'conclusion': 'Kết quả chính thức tổng hợp',
              'instructions': 'Lời dặn tổng hợp',
            },
            'patient': {'name': 'Bệnh Nhân Tổng Hợp'},
            'events': [],
            'recommendations': [],
          });
        throw StateError('Unexpected route ${r.method} ${r.url}');
      },
    );
    await auth.login('synthetic', 'synthetic-password');
    ApiService.configure(auth);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    ApiService.notificationCount.dispose();
    auth.dispose();
  }
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  test(
    'titles distinguish proposal revisions and time is Vietnam regardless UTC day',
    () {
      expect(
        notificationTitle({
          'type': 'FOLLOWUP_PROPOSED',
          'recommendationRevision': 0,
        }),
        'Bác sĩ đề nghị tái khám',
      );
      expect(
        notificationTitle({
          'type': 'FOLLOWUP_PROPOSED',
          'recommendationRevision': 2,
        }),
        'Đã cập nhật đề nghị tái khám',
      );
      expect(
        notificationTime({'createdAt': '2026-10-27T18:15:00Z'}),
        '28/10/2026 · 01:15',
      );
      expect(notificationTime({}), 'Thời gian chưa cập nhật');
    },
  );
  testWidgets('real count badge polls only visible/foreground and hides zero', (
    t,
  ) async {
    final d = Demo();
    await d.init();
    Widget view(bool active) => MaterialApp(
      home: Scaffold(body: PatientNotificationBell(active: active)),
    );
    await t.pumpWidget(view(true));
    await t.pumpAndSettle();
    expect(
      t
          .widget<Badge>(
            find.byKey(const ValueKey('patient-notification-badge')),
          )
          .isLabelVisible,
      true,
    );
    expect(find.text('5'), findsOneWidget);
    final first = d.countCalls;
    await t.pump(const Duration(seconds: 31));
    await t.pumpAndSettle();
    expect(d.countCalls, greaterThan(first));
    await t.pumpWidget(view(false));
    await t.pumpAndSettle();
    final hidden = d.countCalls;
    await t.pump(const Duration(seconds: 31));
    expect(d.countCalls, hidden);
    await t.pumpWidget(view(true));
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    final paused = d.countCalls;
    await t.pump(const Duration(seconds: 31));
    expect(d.countCalls, paused);
    d.items = [];
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(ApiService.notificationCount.count, 0);
    expect(t.widget<Badge>(find.byType(Badge)).isLabelVisible, false);
    Navigator.of(t.element(find.byType(PatientNotificationBell))).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Covered')),
          body: const SizedBox(),
        ),
      ),
    );
    await t.pumpAndSettle();
    final covered = d.countCalls;
    await t.pump(const Duration(seconds: 31));
    expect(d.countCalls, covered);
    await t.pageBack();
    await t.pumpAndSettle();
    await d.close(t);
  });
  testWidgets(
    'notification proposals open exact recommendation and reuse booking form, not just source',
    (t) async {
      final d = Demo();
      await d.init();
      await t.pumpWidget(const MaterialApp(home: NotificationsScreen()));
      await t.pumpAndSettle();
      expect(find.text('Đã cập nhật đề nghị tái khám'), findsOneWidget);
      await tap(t, find.text('Đã cập nhật đề nghị tái khám'));
      expect(
        t
            .widget<FollowupBookingScreen>(find.byType(FollowupBookingScreen))
            .recommendationId,
        8,
      );
      expect(find.byType(BookingForm), findsOneWidget);
      expect(
        find.textContaining('Lời dặn tái khám tổng hợp đã cập nhật'),
        findsOneWidget,
      );
      expect(d.calls.contains('PATCH /notifications/5/read'), true);
      expect(
        d.calls.any((s) => s == 'POST /patient/create-appointment'),
        false,
      );
      await t.pageBack();
      await t.pumpAndSettle();
      expect(ApiService.notificationCount.count, 4);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('notification-5')),
          matching: find.textContaining('Đã đọc'),
        ),
        findsOneWidget,
      );
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('notification-3')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(t, find.byKey(const ValueKey('notification-3')));
      expect(
        t
            .widget<VisitDetailScreen>(find.byType(VisitDetailScreen))
            .appointmentId,
        19,
      );
      await t.scrollUntilVisible(
        find.text('Xem kết quả khám'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Xem kết quả khám'), findsOneWidget);
      expect(find.text('Lưu nháp'), findsNothing);
      await d.close(t);
    },
  );
  testWidgets(
    'read/unread server filter and read all update count and true empty state',
    (t) async {
      final d = Demo();
      await d.init();
      await t.pumpWidget(const MaterialApp(home: NotificationsScreen()));
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('notifications-unread')));
      await tap(t, find.byKey(const ValueKey('notifications-read-all')));
      expect(ApiService.notificationCount.count, 0);
      expect(find.text('Không có thông báo chưa đọc.'), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('notifications-all')));
      expect(find.byKey(const ValueKey('notification-5')), findsOneWidget);
      await d.close(t);
    },
  );
  testWidgets(
    'pagination does not truncate old unread and reason is real event text',
    (t) async {
      final d = Demo();
      await d.init();
      d.items = [
        for (var id = 35; id > 0; id--) {...notices().last, 'id': id},
      ];
      await t.pumpWidget(const MaterialApp(home: NotificationsScreen()));
      await t.pumpAndSettle();
      expect(ApiService.notificationCount.count, 35);
      await t.scrollUntilVisible(
        find.text('Xem thêm thông báo'),
        600,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(t, find.text('Xem thêm thông báo'));
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('notification-1')),
        600,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('notification-1')), findsOneWidget);
      expect(d.queries.every((q) => q['limit'] == '30'), true);
      expect(d.queries.any((q) => q['beforeId'] == '6'), true);
      final loaded = d.queries.length;
      await t.pump(const Duration(seconds: 31));
      await t.pumpAndSettle();
      expect(d.queries.length, loaded);
      expect(find.byKey(const ValueKey('notification-1')), findsOneWidget);
      await d.close(t);
    },
  );
  testWidgets(
    'error retry and forbidden target explain without sample or crash',
    (t) async {
      final d = Demo();
      await d.init();
      d.fail = true;
      await t.pumpWidget(const MaterialApp(home: NotificationsScreen()));
      await t.pumpAndSettle();
      expect(find.text('Thử lại'), findsOneWidget);
      d.fail = false;
      await tap(t, find.text('Thử lại'));
      d.missing = true;
      await tap(t, find.text('Đã cập nhật đề nghị tái khám'));
      expect(find.textContaining('không còn truy cập được'), findsOneWidget);
      expect(find.byType(FollowupBookingScreen), findsNothing);
      expect(ApiService.notificationCount.count, 4);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('notification-5')),
          matching: find.textContaining('Đã đọc'),
        ),
        findsOneWidget,
      );
      await d.close(t);
    },
  );
  testWidgets('logout/login resets list, filter and old badge identity', (
    t,
  ) async {
    final d = Demo();
    await d.init();
    await t.pumpWidget(const MaterialApp(home: NotificationsScreen()));
    await t.pumpAndSettle();
    await tap(t, find.byKey(const ValueKey('notifications-unread')));
    await d.auth.logout();
    d.patient = 732;
    d.items = [];
    await d.auth.login('second', 'synthetic-password');
    await t.pump();
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('notification-5')), findsNothing);
    expect(find.text('Chưa có thông báo.'), findsOneWidget);
    expect(ApiService.notificationCount.count, 0);
    expect(
      t
          .widget<ChoiceChip>(find.byKey(const ValueKey('notifications-all')))
          .selected,
      true,
    );
    await d.close(t);
  });
  testWidgets(
    'counter drops late old-session response instead of replacing new count',
    (t) async {
      final d = Demo();
      await d.init();
      final old = Completer<int>();
      var calls = 0;
      final store = PatientNotificationCount(
        d.auth,
        () => ++calls == 1 ? old.future : Future.value(7),
      );
      store.setVisible('test', true);
      await d.auth.logout();
      d.patient = 732;
      await d.auth.login('second', 'synthetic-password');
      await t.pump();
      await store.refresh();
      expect(store.count, 7);
      old.complete(1);
      await t.pump();
      expect(store.count, 7);
      store.dispose();
      await d.close(t);
    },
  );
  for (final font in [1.0, 2.0])
    testWidgets('notification layout render $font', (t) async {
      t.view.physicalSize = Size(font == 1 ? 720 : 640, 1280);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.runAsync(() async {
        for (final pair in [
          ('NotificationRender', 'Roboto-Regular.ttf'),
          ('MaterialIcons', 'MaterialIcons-Regular.otf'),
        ]) {
          final f = File(
            '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/${pair.$2}',
          );
          if (await f.exists()) {
            final loader = FontLoader(pair.$1);
            loader.addFont(
              f.readAsBytes().then((b) => ByteData.sublistView(b)),
            );
            await loader.load();
          }
        }
      });
      final d = Demo();
      await d.init();
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              useMaterial3: true,
              colorSchemeSeed: Colors.teal,
              fontFamily: 'NotificationRender',
            ),
            builder: (c, w) => MediaQuery(
              data: MediaQuery.of(c).copyWith(
                textScaler: TextScaler.linear(font),
                padding: const EdgeInsets.only(top: 24, bottom: 24),
              ),
              child: w!,
            ),
            home: const NotificationsScreen(),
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
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final dir = Directory(
          'build/renders',
        );
        await dir.create(recursive: true);
        await File(
          '${dir.path}/notifications-$font.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('notification-2')),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.textContaining('Lý do từ chối tổng hợp thật từ event'),
        findsOneWidget,
      );
      expect(t.takeException(), null);
      await d.close(t);
    });
}
