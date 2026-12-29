import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/models/appointment_model.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/auth_service.dart';
import 'package:frontend/views/patient/appointment_dashboard_screen.dart';
import 'package:frontend/views/patient/medical_history_screen.dart';
import 'package:frontend/widgets/appointment_filter_sheet.dart';
import 'package:frontend/widgets/visit_detail_screen.dart';
import 'auth_test_support.dart';

Map<String, dynamic> row(
  int id,
  int status, {
  String? time,
  int doctor = 11,
  bool link = false,
  String? note,
}) => {
  'id': id,
  'doctorId': doctor,
  'doctorName': 'Bác sĩ DEMO ${doctor == 11 ? 1 : 2} (abcdef1234)',
  'apTime':
      time ??
      DateTime.now().add(const Duration(days: 1)).toUtc().toIso8601String(),
  'confirmCondition': status,
  'note': note ?? '',
  if (link) 'parentAppointmentId': 50,
  if (link) 'followupRecommendationId': 7,
};
List<Map<String, dynamic>> dataset() => [
  row(1, 0, note: 'Có chữ tái khám nhưng không liên kết'),
  row(2, 1, doctor: 22),
  row(3, -2),
  row(4, -1),
  row(5, 2),
  row(6, 1, note: 'Nháp không được công bố'),
  row(7, 2),
  row(8, 0, link: true, doctor: 22),
  row(
    9,
    0,
    time: DateTime.now()
        .subtract(const Duration(hours: 1))
        .toUtc()
        .toIso8601String(),
  ),
];
Map<String, dynamic> visit(int id) => {
  'appointment': dataset().firstWhere((a) => a['id'] == id),
  'patient': {'name': 'Bệnh Nhân Tổng Hợp'},
  'events': [],
  'recommendations': [],
  'followupAppointments': [],
  'encounter': id == 5
      ? {
          'finalizedAt': '2026-10-27T01:00:00Z',
          'conclusion': 'Kết luận tổng hợp chính thức',
          'observations': 'Ghi nhận tổng hợp',
          'instructions': 'Lời dặn tổng hợp',
        }
      : null,
};
Future<AuthService> setup({
  bool Function()? fail,
  bool Function()? empty,
  List<String>? calls,
  Completer<List<dynamic>>? wait,
}) async {
  final auth = mockAuth(
    handler: (r) async {
      calls?.add('${r.method} ${r.url.path}');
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
      if (r.url.path == '/patient/731/appointments') {
        if (fail?.call() == true) return jsonResponse({}, 500);
        return jsonResponse(
          wait == null
              ? (empty?.call() == true ? [] : dataset())
              : await wait.future,
        );
      }
      if (r.url.path == '/patient/availability')
        return jsonResponse({
          'date': r.url.queryParameters['date'],
          'slotMinutes': 15,
          'periods': [
            {'id': 'morning', 'start': '08:00', 'end': '12:00'},
          ],
          'doctors': [
            {
              'id': 71,
              'name': 'Bác sĩ thử',
              'active': true,
              'slots': [
                {'time': '08:00', 'status': 'free'},
              ],
            },
          ],
        });
      if (r.url.path.startsWith('/visits/'))
        return jsonResponse(visit(int.parse(r.url.path.split('/').last)));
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
  auth.dispose();
}

void main() {
  testWidgets('results error retry and genuine empty state', (t) async {
    var fail = true;
    final auth = await setup(fail: () => fail, empty: () => true);
    await t.pumpWidget(const MaterialApp(home: MedicalHistoryScreen()));
    await t.pumpAndSettle();
    expect(find.text('Thử lại'), findsOneWidget);
    fail = false;
    await tap(t, find.text('Thử lại'));
    expect(find.text('Chưa có kết quả khám chính thức.'), findsOneWidget);
    await clean(t, auth);
  });
  testWidgets('filter rejects inverted date range without applying', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => showModalBottomSheet(
                context: c,
                isScrollControlled: true,
                builder: (_) => const FractionallySizedBox(
                  heightFactor: .9,
                  child: AppointmentFilterSheet(
                    initial: AppointmentFilter(
                      from: '2026-10-29',
                      to: '2026-10-28',
                    ),
                    doctors: {},
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tap(t, find.text('Open'));
    await tap(t, find.byKey(const ValueKey('apply-filter')));
    expect(find.byType(AppointmentFilterSheet), findsOneWidget);
    expect(
      find.text('Ngày bắt đầu phải trước hoặc bằng ngày kết thúc.'),
      findsOneWidget,
    );
    await t.pumpWidget(const SizedBox());
  });
  test(
    '15 minute boundaries keep current slot and real state; terminal regardless date',
    () {
      final start = DateTime.parse('2026-10-28T08:00:00+07:00'),
          end = start.add(const Duration(minutes: 15));
      for (final state in [0, 1, 4]) {
        final a = Appointment.fromJson(
          row(1, state, time: start.toIso8601String()),
        );
        expect(a.isUpcomingAt(start), true);
        expect(a.timeLabel(start), 'Đang trong khung khám');
        expect(
          a.isUpcomingAt(end.subtract(const Duration(microseconds: 1))),
          true,
        );
        expect(a.isUpcomingAt(end), false);
        expect(a.isHistoryAt(end), true);
        expect(a.confirmCondition, state);
        expect(a.timeLabel(end), 'Đã qua khung giờ · chưa hoàn tất');
      }
      for (final state in [-2, -1, 2, 3]) {
        final a = Appointment.fromJson(
          row(
            2,
            state,
            time: end.add(const Duration(days: 10)).toIso8601String(),
          ),
        );
        expect(a.isUpcomingAt(start), false);
        expect(a.isHistoryAt(start), true);
      }
    },
  );
  test(
    'linked followup + pending + doctor + inclusive Vietnam dates; note is not a link',
    () {
      final rows = [
        row(1, 0, time: '2026-10-27T17:00:00Z', link: true, doctor: 22),
        row(2, 0, time: '2026-10-28T16:59:59Z', link: true, doctor: 22),
        row(3, 0, time: '2026-10-28T17:00:00Z', link: true, doctor: 22),
        row(
          4,
          0,
          time: '2026-10-28T08:00:00+07:00',
          note: 'tái khám',
          doctor: 22,
        ),
        row(5, 1, time: '2026-10-28T08:00:00+07:00', link: true, doctor: 22),
      ].map(Appointment.fromJson).toList();
      const filter = AppointmentFilter(
        status: 0,
        doctorId: 22,
        kind: AppointmentKind.followup,
        from: '2026-10-28',
        to: '2026-10-28',
      );
      expect(
        filter
            .apply(rows, AppointmentGroup.all, DateTime.utc(2026, 10, 27))
            .map((a) => a.id),
        [2, 1],
      );
      expect(rows[3].isFollowup, false);
    },
  );
  test('stable sorting and groups form a partition of supported states', () {
    final now = DateTime.utc(2026, 10, 27),
        data = [
          for (final id in [1, 3, 2])
            Appointment.fromJson(row(id, 0, time: '2026-10-28T08:00:00+07:00')),
          Appointment.fromJson(row(4, -1, time: '2026-10-28T08:00:00+07:00')),
        ];
    const f = AppointmentFilter();
    expect(f.apply(data, AppointmentGroup.upcoming, now).map((a) => a.id), [
      1,
      2,
      3,
    ]);
    expect(f.apply(data, AppointmentGroup.all, now).map((a) => a.id), [
      4,
      3,
      2,
      1,
    ]);
    expect(f.apply(data, AppointmentGroup.history, now).map((a) => a.id), [4]);
  });
  testWidgets('showing a new booking exits history', (t) async {
    final auth = await setup();
    await t.pumpWidget(const MaterialApp(home: AppointmentScreen()));
    await t.pumpAndSettle();
    await tap(t, find.byKey(const ValueKey('group-history')));
    expect(find.byKey(const ValueKey('appointment-1')), findsNothing);
    ApiService.showNewBooking.value++;
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('appointment-1')), findsOneWidget);
    await clean(t, auth);
  });

  testWidgets(
    'group navigation compact cards and overdue pending keeps real status',
    (t) async {
      final auth = await setup();
      await t.pumpWidget(const MaterialApp(home: AppointmentScreen()));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('appointment-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('appointment-3')), findsNothing);
      await tap(t, find.byKey(const ValueKey('group-history')));
      expect(find.textContaining('đã được khám'), findsOneWidget);
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('appointment-9')),
        400,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Đã qua khung giờ · chưa hoàn tất'), findsOneWidget);
      expect(find.text('Chờ duyệt'), findsOneWidget);
      await clean(t, auth);
    },
  );
  testWidgets(
    'combined filter apply, cancel sheet and clear; no match is not never booked',
    (t) async {
      final auth = await setup();
      await t.pumpWidget(const MaterialApp(home: AppointmentScreen()));
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('open-filters')));
      await tap(t, find.byKey(const ValueKey('filter-kind')));
      await t.tap(find.text('Tái khám').last);
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('filter-status')));
      await t.tap(find.text('Chờ duyệt').last);
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('apply-filter')));
      expect(find.byKey(const ValueKey('appointment-8')), findsOneWidget);
      expect(find.byKey(const ValueKey('appointment-1')), findsNothing);
      await tap(t, find.byKey(const ValueKey('open-filters')));
      Navigator.of(t.element(find.byType(AppointmentFilterSheet))).pop();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('appointment-8')), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('group-history')));
      expect(find.textContaining('Không có lịch khớp bộ lọc'), findsOneWidget);
      expect(find.text('Bạn chưa có lịch hẹn nào.'), findsNothing);
      await tap(t, find.byTooltip('Xóa bộ lọc'));
      expect(find.textContaining('Đang lọc:'), findsNothing);
      await clean(t, auth);
    },
  );
  testWidgets(
    'booking tab preserves the existing note draft through list/filter changes',
    (t) async {
      final auth = await setup();
      await t.pumpWidget(const MaterialApp(home: AppointmentScreen()));
      await t.pumpAndSettle();
      await tap(t, find.text('Đặt lịch mới').first);
      await tap(t, find.byKey(const ValueKey('booking-selector')));
      await tap(t, find.byKey(const ValueKey('doctor-71')));
      await tap(t, find.byKey(const ValueKey('slot-71-08:00')));
      await tap(t, find.text('Dùng lựa chọn này'));
      await tap(t, find.text('Tiếp tục'));
      final note = find.widgetWithText(
        TextField,
        'Ghi chú thêm (tùy chọn)',
      );
      await t.ensureVisible(note);
      await t.enterText(note, 'Ghi chú tổng hợp giữ draft');
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('group-all')));
      await tap(t, find.text('Đặt lịch mới').first);
      await tap(t, find.text('Tiếp tục'));
      expect(find.text('Ghi chú tổng hợp giữ draft'), findsOneWidget);
      await clean(t, auth);
    },
  );
  testWidgets(
    'official results only finalized, no draft fetch or booking PDF shortcut',
    (t) async {
      final calls = <String>[];
      final auth = await setup(calls: calls);
      await t.pumpWidget(const MaterialApp(home: MedicalHistoryScreen()));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('official-result-5')), findsOneWidget);
      expect(find.byKey(const ValueKey('official-result-7')), findsNothing);
      expect(find.text('Kết luận tổng hợp chính thức'), findsOneWidget);
      expect(calls.contains('GET /visits/6'), false);
      expect(find.text('Xem phiếu hẹn'), findsNothing);
      await tap(t, find.text('Xem kết quả khám'));
      expect(
        t
            .widget<VisitDetailScreen>(find.byType(VisitDetailScreen))
            .appointmentId,
        5,
      );
      expect(find.text('Xem phiếu hẹn'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Xem kết quả khám'),150,scrollable:find.byType(Scrollable).first);
      expect(find.text('Xem kết quả khám'), findsOneWidget);
      await clean(t, auth);
    },
  );
  testWidgets('error retry and session logout drops filters/late list data', (
    t,
  ) async {
    var fail = true;
    final auth = await setup(fail: () => fail);
    await t.pumpWidget(const MaterialApp(home: AppointmentScreen()));
    await t.pumpAndSettle();
    expect(find.text('Thử lại'), findsOneWidget);
    fail = false;
    await tap(t, find.text('Thử lại'));
    expect(find.byKey(const ValueKey('appointment-1')), findsOneWidget);
    await auth.logout();
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('appointment-1')), findsNothing);
    await clean(t, auth);
  });
  testWidgets('loading then dispose ignores late response', (t) async {
    final wait = Completer<List<dynamic>>();
    final auth = await setup(wait: wait);
    await t.pumpWidget(const MaterialApp(home: AppointmentScreen()));
    await t.pump();
    expect(find.bySemanticsLabel('Đang tải nội dung'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    wait.complete(dataset());
    await t.pumpAndSettle();
    expect(t.takeException(), null);
    auth.dispose();
  });
  for (final font in [1.0, 2.0])
    testWidgets('history/filter/result render $font', (t) async {
      t.view.physicalSize = Size(font == 1 ? 720 : 640, 1280);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.runAsync(() async {
        for (final pair in [
          ('HistoryRender', 'Roboto-Regular.ttf'),
          ('MaterialIcons', 'MaterialIcons-Regular.otf'),
        ]) {
          final file = File(
            '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/${pair.$2}',
          );
          if (await file.exists()) {
            final loader = FontLoader(pair.$1);
            loader.addFont(
              file.readAsBytes().then((b) => ByteData.sublistView(b)),
            );
            await loader.load();
          }
        }
      });
      final auth = await setup(), key = GlobalKey();
      Widget app(Widget home) => RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: Colors.teal,
            fontFamily: 'HistoryRender',
          ),
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(c).copyWith(
              textScaler: TextScaler.linear(font),
              padding: const EdgeInsets.only(top: 24, bottom: 24),
            ),
            child: w!,
          ),
          home: home,
        ),
      );
      Future<void> save(String name) async {
        expect(t.takeException(), null);
        await t.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final b = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory(
            'build/renders',
          );
          await dir.create(recursive: true);
          await File(
            '${dir.path}/$name-$font.png',
          ).writeAsBytes(b!.buffer.asUint8List());
          image.dispose();
        });
      }

      await t.pumpWidget(app(const AppointmentScreen()));
      await t.pumpAndSettle();
      await save('appointments');
      await tap(t, find.byKey(const ValueKey('open-filters')));
      await save('filters');
      expect(
        find.byKey(const ValueKey('apply-filter')).hitTestable(),
        findsOneWidget,
      );
      Navigator.of(t.element(find.byType(AppointmentFilterSheet))).pop();
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app(const MedicalHistoryScreen()));
      await t.pumpAndSettle();
      await save('results');
      await clean(t, auth);
    });
}
