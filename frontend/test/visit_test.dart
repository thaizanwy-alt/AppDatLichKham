import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:frontend/services/api_service.dart';
import 'package:frontend/views/doctor/doctor_home_screen.dart';
import 'package:frontend/views/doctor/doctor_main_screen.dart';
import 'package:frontend/views/doctor/doctor_patient_list_screen.dart';
import 'package:frontend/widgets/visit_detail_screen.dart';
import 'package:frontend/widgets/notifications_screen.dart';
import 'package:frontend/widgets/appointment_pdf_screen.dart';
import 'auth_test_support.dart';

Map<String, dynamic> visitJson({
  int state = 1,
  int revision = 1,
  Map<String, dynamic>? encounter,
  List<Map<String, dynamic>> events = const [],
}) => {
  'appointment': {
    'id': 19,
    'doctorName': 'Bác sĩ Tổng Hợp',
    'apTime': '2026-10-27T00:15:00Z',
    'confirmCondition': state,
    'workflowStatus': state == 1 ? 6 : state,
    'permissions': {'canWrite': state == 1},
    'revision': revision,
    'note': 'Lý do bệnh nhân',
  },
  'patient': {'name': 'Bệnh Nhân Tổng Hợp'},
  'encounter': encounter,
  'events': events,
  'aiReport': null,
};
Map<String, dynamic> loginJson(String role) => {
  'accessToken': syntheticToken(
    DateTime.now().add(const Duration(minutes: 15)),
  ),
  'tokenType': 'Bearer',
  'expiresIn': 900,
  'account': accountJson(role),
};
Future<void> visibleTap(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

class _Routes extends NavigatorObserver {
  int dialogs = 0, pages = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is DialogRoute) dialogs++;
    if (route is PageRoute && previousRoute != null) pages++;
  }
}

void main() {
  testWidgets('QA64 doctor loses access while the visit stays open', (t) async {
    var transferred = false;
    var reads = 0;
    final auth = mockAuth(
      role: 'DOCTOR',
      handler: (r) async {
        if (r.url.path == '/auth/login')
          return jsonResponse(loginJson('DOCTOR'));
        if (r.url.path == '/auth/me')
          return jsonResponse({'account': accountJson('DOCTOR')});
        if (r.url.path != '/visits/19') return jsonResponse({'count': 0});
        reads++;
        if (transferred) return jsonResponse({'message': 'Not found'}, 404);
        final visit = visitJson(state: 5);
        visit['appointment']['care'] = 'REQUEST';
        return jsonResponse(visit);
      },
    );
    await auth.login('synthetic', 'synthetic-password');
    ApiService.configure(auth);
    await t.pumpWidget(
      const MaterialApp(
        home: VisitDetailScreen(appointmentId: 19, isDoctor: true),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Bệnh Nhân Tổng Hợp'), findsOneWidget);
    transferred = true;
    await t.pump(const Duration(seconds: 12));
    await t.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('Bệnh Nhân Tổng Hợp'), findsNothing);
    await t.pumpWidget(const SizedBox());
    ApiService.notificationCount.dispose();
    auth.dispose();
  });
  testWidgets(
    'source uses active child of this recommendation and refreshes after cancellation',
    (t) async {
      var cancelled = false;
      final calls = <String>[];
      final auth = mockAuth(
        handler: (r) async {
          if (r.url.path == '/auth/login') {
            return jsonResponse(loginJson('PATIENT'));
          }
          if (r.url.path == '/auth/me') {
            return jsonResponse({'account': accountJson('PATIENT')});
          }
          calls.add(r.url.path);
          if (r.url.path == '/visits/92') {
            final child = visitJson(state: 0);
            child['appointment']['id'] = 92;
            return jsonResponse(child);
          }
          final v = visitJson(state: 2);
          v['recommendations'] = [
            {
              'id': 7,
              'sourceAppointmentId': 19,
              'advice': 'QA',
              'fromDate': '2026-12-28',
              'toDate': '2027-01-03',
            },
          ];
          v['followupAppointments'] = [
            for (final id in [90, 91, 92])
              {
                'id': id,
                'followupRecommendationId': id == 90 ? 6 : 7,
                'doctorName': 'QA',
                'apTime': '2026-12-29T09:00:00+07:00',
                'confirmCondition': id == 91 || id == 92 && cancelled ? 3 : 0,
              },
          ];
          return jsonResponse(v);
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      try {
        await t.pumpWidget(
          const MaterialApp(home: VisitDetailScreen(appointmentId: 19)),
        );
        await t.pumpAndSettle();
        await visibleTap(t, find.text('Xem lịch tái khám #92'));
        expect(calls, ['/visits/19', '/visits/92']);
        cancelled = true;
        await t.pageBack();
        await t.pumpAndSettle();
        expect(find.text('Xem đề nghị tái khám'), findsOneWidget);
        expect(calls.last, '/visits/19');
      } finally {
        await t.pumpWidget(const SizedBox());
        await auth.logout();
      }
    },
  );
  for (final paused in [true, false]) {
    for (final scale in [1.0, 1.35]) {
      for (final mode in [
        'ok',
        'lost',
        'offline',
        'stale',
        'slow',
        'logout',
        'switch',
        'back',
        'blocked',
      ]) {
        testWidgets('handoff overlap $mode paused=$paused scale=$scale', (
          t,
        ) async {
          t.view.physicalSize = const Size(720, 1280);
          t.view.devicePixelRatio = 2;
          addTearDown(t.view.reset);
          final routes = _Routes();
          final pending = Completer<void>();
          final selected = ValueNotifier(19);
          addTearDown(selected.dispose);
          var posts = 0, events = 0, reads = 0, pdf = 0;
          final auth = mockAuth(
            role: 'DOCTOR',
            handler: (r) async {
              switch (r.url.path) {
                case '/auth/login':
                  return jsonResponse(loginJson('DOCTOR'));
                case '/auth/me':
                  return jsonResponse({'account': accountJson('DOCTOR')});
                case '/care/19':
                  posts++;
                  expect(jsonDecode(r.body), {
                    'action': 'request',
                    'revision': 1,
                  });
                  if (mode == 'blocked' && posts == 1) {
                    return jsonResponse({}, 503);
                  }
                  if (mode == 'stale') return jsonResponse({}, 409);
                  if (['slow', 'back', 'logout', 'switch'].contains(mode)) {
                    await pending.future;
                  }
                  events++;
                  return jsonResponse(
                    {},
                    ['lost', 'offline'].contains(mode) ? 502 : 201,
                  );
                case '/visits/20':
                  final other = visitJson(state: 0);
                  other['appointment']['id'] = 20;
                  other['patient']['name'] = 'QA lượt khác';
                  return jsonResponse(other);
                case '/appointments/19/pdf':
                  pdf++;
                  return jsonResponse({}, 403);
                case '/visits/19':
                  reads++;
                  if (pdf > 0) return jsonResponse({}, 404);
                  if (mode == 'offline' && reads == 2) {
                    return jsonResponse({}, 503);
                  }
                  final changed = events > 0 || (mode == 'stale' && posts > 0);
                  final v = visitJson(
                    state: paused ? 6 : 5,
                    revision: changed ? 2 : 1,
                    encounter: paused
                        ? {
                            'observations': 'Bản QA',
                            'instructions': '',
                            'conclusion': '',
                          }
                        : null,
                  );
                  v['appointment']['note'] = 'QA\n1\n2\n3\n4\n5\n6';
                  v['appointment']['permissions'] = {'canWrite': false};
                  if (changed || paused) {
                    v['appointment']['care'] = changed ? 'REQUEST' : 'PAUSED';
                  }
                  return jsonResponse(v);
                default:
                  return jsonResponse({});
              }
            },
          );
          await auth.login('synthetic', 'synthetic-password');
          ApiService.configure(auth);
          try {
            await t.pumpWidget(
              MaterialApp(
                navigatorObservers: [routes],
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: ValueListenableBuilder<int>(
                  valueListenable: selected,
                  builder: (_, id, _) =>
                      VisitDetailScreen(appointmentId: id, isDoctor: true),
                ),
              ),
            );
            await t.pumpAndSettle();
            final open = find.text('Yêu cầu chuyển giao');
            await t.scrollUntilVisible(
              open,
              120,
              scrollable: find.byType(Scrollable).first,
            );
            await t.ensureVisible(open);
            await t.pumpAndSettle();
            final xy = t.getCenter(open);
            await t.tapAt(xy);
            await t.tapAt(xy);
            await t.pumpAndSettle();
            expect(routes.dialogs, 1);
            expect(posts, 0);
            final point = t.getCenter(find.text('Gửi yêu cầu'));
            final slip = find.text('Xem phiếu hẹn');
            String rect() => slip.evaluate().isEmpty
                ? 'none'
                : t
                      .getRect(
                        find.ancestor(
                          of: slip,
                          matching: find.bySubtype<TextButton>(),
                        ),
                      )
                      .toString();
            final before = rect();
            final first = await t.startGesture(point);
            await first.up();
            await t.pump();
            final delay = mode == 'lost'
                ? 240
                : mode == 'ok'
                ? 180
                : mode == 'slow'
                ? 320
                : 80;
            await t.pump(Duration(milliseconds: delay));
            await t.pump();
            final after = rect();
            final second = await t.startGesture(point);
            await second.up();
            await t.pump(const Duration(milliseconds: 320));
            await t.pump();
            if (mode == 'logout') await auth.logout();
            if (mode == 'back') await t.pumpWidget(const SizedBox());
            if (mode == 'switch') {
              selected.value = 20;
              await t.pump();
            }
            pending.complete();
            if (mode == 'logout') await t.pumpWidget(const SizedBox());
            await t.pump(const Duration(seconds: 5));
            await t.pumpAndSettle();
            await t.pump(const Duration(seconds: 5));
            await t.pumpAndSettle();
            debugPrint(
              'handoff $mode $point +${delay}ms $before -> $after dialog=${routes.dialogs} pages=${routes.pages} pdf=$pdf post=$posts event=$events reads=$reads',
            );
            expect([routes.dialogs, routes.pages, pdf, posts], [1, 0, 0, 1]);
            if (mode == 'switch') {
              expect(find.textContaining('QA lượt khác'), findsOneWidget);
              expect(find.textContaining('Bản QA'), findsNothing);
              expect(reads, 1);
              return;
            }
            if (mode == 'logout' || mode == 'back') {
              expect(reads, 1);
              return;
            }
            if (mode == 'offline') {
              expect(open, findsNothing);
              await t.tap(find.byIcon(Icons.refresh));
              await t.pumpAndSettle();
            }
            if (mode == 'blocked') {
              expect(events, 0);
              expect(reads, 2);
              await visibleTap(t, open);
              await t.tap(find.text('Gửi yêu cầu'));
              await t.pumpAndSettle();
              expect(posts, 2);
            }
            expect(events, mode == 'stale' ? 0 : 1);
            expect(open, findsNothing);
            await t.scrollUntilVisible(
              slip,
              100,
              scrollable: find.byType(Scrollable).first,
            );
            if (paused) expect(find.textContaining('Bản QA'), findsWidgets);
            await visibleTap(t, slip);
            expect(routes.pages, 1);
            expect(pdf, 1);
            await t.pageBack();
            await t.pumpAndSettle();
            expect(slip, findsNothing);
            expect(find.textContaining('Bản QA'), findsNothing);
          } finally {
            await t.pumpWidget(const SizedBox());
            await auth.logout();
          }
        });
      }
    }
  }
  for (final paused in [false, true]) {
    testWidgets(
      'transfer • dismiss / back / cancel send nothing, confirm once (paused=$paused)',
      (t) async {
        var requests = 0;
        final auth = mockAuth(
          role: 'DOCTOR',
          handler: (r) async {
            if (r.url.path == '/auth/login')
              return jsonResponse(loginJson('DOCTOR'));
            if (r.url.path == '/auth/me')
              return jsonResponse({'account': accountJson('DOCTOR')});
            if (r.url.path == '/care/19') {
              expect(jsonDecode(r.body), {'action': 'request', 'revision': 1});
              requests++;
              return jsonResponse({'ok': true});
            }
            final v = visitJson(state: 5);
            if (requests > 0 || paused)
              v['appointment']['care'] = requests > 0 ? 'REQUESTED' : 'PAUSED';
            return jsonResponse(v);
          },
        );
        await auth.login('synthetic', 'synthetic-password');
        ApiService.configure(auth);
        await t.pumpWidget(
          const MaterialApp(
            home: VisitDetailScreen(appointmentId: 19, isDoctor: true),
          ),
        );
        await t.pumpAndSettle();
        for (var i = 0; i < 4; i++) {
          await visibleTap(t, find.text('Yêu cầu chuyển giao'));
          expect(
            find.text('Gửi yêu cầu chuyển giao lượt #19?'),
            findsOneWidget,
          );
          expect(requests, 0);
          if (i == 0) {
            await t.tapAt(const Offset(2, 2));
          }
          if (i == 1) {
            await t.binding.handlePopRoute();
          }
          if (i == 2) {
            await t.tap(find.text('Quay lại'));
          }
          if (i == 3) {
            final point = t.getCenter(find.text('Gửi yêu cầu'));
            await t.tapAt(point);
            await t.tapAt(point);
          }
          await t.pumpAndSettle();
        }
        expect(requests, 1);
        await t.pumpWidget(const SizedBox());
        await auth.logout();
      },
    );
  }

  testWidgets(
    'workflow check-in, start and no-show require server permission and confirmation',
    (t) async {
      var phase = 1;
      final calls = <String>[];
      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (r) async {
          if (r.url.path == '/auth/login')
            return jsonResponse(loginJson('DOCTOR'));
          if (r.url.path == '/auth/me')
            return jsonResponse({'account': accountJson('DOCTOR')});
          if (r.method == 'POST') {
            calls.add(r.url.path);
            phase = switch (r.url.path.split('/').last) {
              'check-in' => 5,
              'start' => 6,
              'no-show' => 3,
              _ => throw StateError('unexpected'),
            };
          }
          final data = visitJson();
          data['appointment']['workflowStatus'] = phase;
          data['appointment']['permissions'] = {
            'canStart': phase == 5,
            'canCheckIn': phase == 1,
            'canMiss': phase == 1,
            'canWrite': phase == 6,
          };
          return jsonResponse(data);
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await t.pumpWidget(
        const MaterialApp(
          home: VisitDetailScreen(appointmentId: 19, isDoctor: true),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('visit-observations')), findsNothing);
      await visibleTap(t, find.text('Đánh dấu vắng mặt'));
      await t.tap(find.text('Quay lại').last);
      await t.pumpAndSettle();
      expect(calls, isEmpty);
      await visibleTap(t, find.text('Tiếp nhận bệnh nhân'));
      await visibleTap(t, find.text('Bắt đầu khám'));
      expect(calls, ['/visits/19/check-in', '/visits/19/start']);
      await t.scrollUntilVisible(
        find.text('Lưu nháp'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Lưu nháp'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      phase = 1;
      await t.pumpWidget(
        const MaterialApp(
          home: VisitDetailScreen(appointmentId: 19, isDoctor: true),
        ),
      );
      await t.pumpAndSettle();
      await visibleTap(t, find.text('Đánh dấu vắng mặt'));
      await t.tap(find.text('Xác nhận vắng mặt'));
      await t.pumpAndSettle();
      expect(calls.last, '/visits/19/no-show');
      expect(find.text('Lưu nháp'), findsNothing);
      await auth.logout();
      auth.dispose();
    },
  );

  testWidgets(
    'assigned Doctor sees patient-confirmed symptoms apart from the encounter',
    (tester) async {
      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (request) async {
          if (request.url.path == '/auth/login')
            return jsonResponse(loginJson('DOCTOR'));
          if (request.url.path == '/auth/me')
            return jsonResponse({'account': accountJson('DOCTOR')});
          if (request.url.path == '/visits/19') {
            return jsonResponse({
              ...visitJson(
                state: 2,
                encounter: {
                  'observations': 'Quan sát tổng hợp',
                  'conclusion': 'Kết luận của bác sĩ',
                  'instructions': 'Hướng dẫn tổng hợp',
                  'finalizedAt': '2026-10-27T00:30:00Z',
                },
              ),
              'symptomIntake': {
                'original': {'symptoms': 'Ho khan tong hop'},
                'model': 'intake-v2',
                'generatedAt': '2026-10-26T23:05:00Z',
                'outputEdited': false,
              },
              'symptomSummary': {
                'symptoms': 'Ho khan tổng hợp',
                'onset': 'Hai ngày trước',
                'progression': null,
              },
            });
          }
          return jsonResponse({}, 404);
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await tester.pumpWidget(
        const MaterialApp(
          home: VisitDetailScreen(appointmentId: 19, isDoctor: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Lời khai ban đầu'), findsOneWidget);
      expect(find.textContaining('06:05 ngày 27/10/2026'), findsOneWidget);
      await tester.ensureVisible(find.text('Lời khai ban đầu'));
      await tester.tap(find.text('Lời khai ban đầu'));
      await tester.pumpAndSettle();
      expect(find.text('Ho khan tong hop'), findsOneWidget);
      await tester.tap(find.text('Lời khai ban đầu'));
      await tester.pumpAndSettle();
      expect(find.text('Tóm tắt triệu chứng'), findsOneWidget);
      expect(find.text('Bệnh nhân đã xác nhận khi đặt lịch.'), findsOneWidget);
      expect(find.text('Ho khan tổng hợp'), findsOneWidget);
      expect(find.text('Chưa cung cấp'), findsOneWidget);
      expect(find.textContaining('Báo cáo AI:'), findsNothing);
      await tester.scrollUntilVisible(
        find.textContaining('Kết luận của bác sĩ'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Kết luận của bác sĩ'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await auth.logout();
      auth.dispose();
    },
  );

  testWidgets(
    'Doctor patient search, scoped history, PDF and return position',
    (tester) async {
      Map<String, dynamic> row(
        int id,
        int patientId,
        String name,
        String time, {
        int doctor = 829,
        int status = 0,
        String state = 'BOOKING',
      }) => {
        'id': id,
        'patientId': patientId,
        'doctorId': doctor,
        'apTime': time,
        'confirmCondition': status,
        'encounterState': state,
        'patient': {'id': patientId, 'name': name},
      };
      final rows = [
        row(101, 77, 'Đặng Văn An', '2026-11-01T00:00:00Z'),
        row(
          102,
          77,
          'Đặng Văn An',
          '2026-11-02T00:00:00Z',
          status: 1,
          state: 'DRAFT',
        ),
        row(
          103,
          77,
          'Đặng Văn An',
          '2026-11-03T00:00:00Z',
          status: 2,
          state: 'FINALIZED',
        ),
        row(104, 77, 'Đặng Văn An', '2026-11-04T00:00:00Z', doctor: 830),
        for (var i = 0; i < 16; i++)
          row(200 + i, 200 + i, 'Đặng Văn Người $i', '2026-11-05T00:00:00Z'),
      ];
      var pdfReads = 0;
      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (r) async {
          switch (r.url.path) {
            case '/auth/login':
              return jsonResponse(loginJson('DOCTOR'));
            case '/auth/me':
              return jsonResponse({'account': accountJson('DOCTOR')});
            case '/doctor/list-appointments/829':
              return jsonResponse(rows);
            case '/visits/103':
              return jsonResponse({
                ...visitJson(
                  state: 2,
                  encounter: {
                    'finalizedAt': '2026-11-03T03:00:00Z',
                    'conclusion': 'Kết luận tổng hợp',
                  },
                ),
                'appointment': rows[2],
                'patient': rows[2]['patient'],
              });
            case '/visits/103/result-pdf':
              pdfReads++;
              return jsonResponse({}, 404);
            default:
              return jsonResponse({}, 404);
          }
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await tester.pumpWidget(
        const MaterialApp(home: DoctorPatientListScreen()),
      );
      await tester.pumpAndSettle();
      final search = find.byType(TextField);
      for (final query in [
        'ĐẶNG VĂN AN',
        'dang   van an',
        'Đa\u0306\u0323ng Văn An',
      ]) {
        await tester.enterText(search, query);
        await tester.pumpAndSettle();
        expect(find.text('Đặng Văn An'), findsOneWidget);
        expect(find.text('PN-77 · 3 lượt'), findsOneWidget);
      }
      await tester.enterText(search, 'dang van');
      await tester.pumpAndSettle();
      const listKey = PageStorageKey('doctor-patient-list');
      final list = find.byKey(listKey);
      final patient = find.byKey(const ValueKey('doctor-patient-77'));
      await tester.scrollUntilVisible(
        patient,
        250,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      final position = tester.widget<ListView>(list).controller!.offset;
      expect(position, greaterThan(0));
      await tester.tap(patient);
      await tester.pumpAndSettle();
      final result = find.text('Kết quả chính thức · #103');
      final draft = find.text('Bản nháp của bác sĩ · #102');
      final booking = find.text('Lịch hẹn · #101');
      expect(
        tester.getTopLeft(result).dy,
        lessThan(tester.getTopLeft(draft).dy),
      );
      expect(
        tester.getTopLeft(draft).dy,
        lessThan(tester.getTopLeft(booking).dy),
      );
      expect(
        find.byKey(const ValueKey('doctor-patient-visit-104')),
        findsNothing,
      );
      await tester.tap(result);
      await tester.pumpAndSettle();
      expect(find.text('Lượt khám #103'), findsOneWidget);
      expect(find.text('Xem phiếu hẹn'), findsOneWidget);
      await visibleTap(tester, find.text('Xem kết quả khám'));
      expect(
        tester
            .widget<AppointmentPdfScreen>(find.byType(AppointmentPdfScreen))
            .result,
        isTrue,
      );
      expect(pdfReads, 1);
      for (var i = 0; i < 3; i++) {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      expect(tester.widget<TextField>(search).controller!.text, 'dang van');
      expect(
        tester.widget<ListView>(list).controller!.offset,
        closeTo(position, 1),
      );
      await tester.pumpWidget(const SizedBox());
      ApiService.notificationCount.dispose();
      auth.dispose();
    },
  );

  testWidgets('Doctor patient list loads, retries and renders empty', (
    tester,
  ) async {
    final first = Completer<http.Response>();
    var calls = 0;
    final auth = mockAuth(
      role: 'DOCTOR',
      handler: (r) async {
        if (r.url.path == '/auth/login')
          return jsonResponse(loginJson('DOCTOR'));
        if (r.url.path == '/auth/me') {
          return jsonResponse({'account': accountJson('DOCTOR')});
        }
        expect(r.url.path, '/doctor/list-appointments/829');
        return ++calls == 1 ? first.future : jsonResponse([]);
      },
    );
    await auth.login('synthetic', 'synthetic-password');
    ApiService.configure(auth);
    await tester.pumpWidget(const MaterialApp(home: DoctorPatientListScreen()));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    first.complete(jsonResponse({}, 500));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Chưa có bệnh nhân trong danh sách.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    ApiService.notificationCount.dispose();
    auth.dispose();
  });

  testWidgets(
    'Doctor home loads, retries and uses clinic dates and ownership',
    (tester) async {
      final first = Completer<http.Response>();
      var calls = 0;
      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (r) async {
          if (r.url.path == '/auth/login') {
            return jsonResponse(loginJson('DOCTOR'));
          }
          if (r.url.path == '/auth/me') {
            return jsonResponse({'account': accountJson('DOCTOR')});
          }
          expect(r.url.path, '/doctor/list-appointments/829');
          if (++calls == 1) return first.future;
          if (calls > 2) return jsonResponse([]);
          Map<String, dynamic> row(
            int id,
            String time,
            int state, {
            int doctor = 829,
          }) => {
            'id': id,
            'doctorId': doctor,
            'apTime': '2026-11-05T$time:00Z',
            'confirmCondition': state,
            'patient': {'name': 'Fixture #$id'},
          };
          return jsonResponse([
            row(20, '17:15', 4),
            row(21, '17:20', 2),
            row(22, '17:01', -2),
            row(33, '17:00', 1, doctor: 830),
            row(18, '16:50', 1),
            row(19, '17:00', 0),
          ]);
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await tester.pumpWidget(
        MaterialApp(
          home: DoctorHomeScreen(
            active: true,
            pendingCount: 1,
            pendingFailed: false,
            refreshPending: () async {},
            openPending: () {},
            openShifts: () {},
            now: () => DateTime.utc(2026, 11, 5, 17, 5),
          ),
        ),
      );
      expect(find.bySemanticsLabel('Đang tải lịch'), findsOneWidget);
      first.complete(jsonResponse({}, 500));
      await tester.pumpAndSettle();
      await visibleTap(tester, find.text('Thử lại'));
      expect(find.textContaining('06/11/2026 · Giờ Việt Nam'), findsOneWidget);
      expect(find.text('3 lịch hôm nay'), findsOneWidget);
      expect(find.text('1 lịch chờ duyệt'), findsOneWidget);
      expect(find.text('Fixture #19'), findsOneWidget);
      expect(find.textContaining('00:00–00:15'), findsOneWidget);
      expect(find.textContaining('Đang trong khung khám'), findsOneWidget);
      expect(find.text('Fixture #33'), findsNothing);
      await tester.tap(find.byTooltip('Làm mới tổng quan'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có lịch hôm nay.'), findsOneWidget);
      expect(find.text('Chưa có lượt khám sắp tới.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      ApiService.notificationCount.dispose();
      auth.dispose();
    },
  );

  testWidgets(
    'Doctor home opens existing tabs and refreshes after visit actions',
    (tester) async {
      final states = {19: 0, 20: 0};
      var phase = 1;
      final when = DateTime.now().toUtc();
      Map<String, dynamic> visit(int id) {
        final state = states[id]!;
        final data = visitJson(state: state, revision: state + 1);
        data['appointment'].addAll({
          'workflowStatus': state == 1 ? phase : state,
          'permissions': {
            'canCheckIn': phase == 1,
            'canStart': phase == 5,
            'canWrite': phase == 6,
          },
          'id': id,
          'doctorId': 829,
          'apTime': when.toIso8601String(),
          'patient': {'name': 'Fixture Visit $id'},
        });
        return data;
      }

      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (r) async {
          if (r.url.path == '/visits/19/check-in') phase = 5;
          if (r.url.path == '/visits/19/start') phase = 6;
          if (r.url.path == '/visits/19/confirm') states[19] = 1;
          if (r.url.path == '/visits/19/complete') states[19] = 2;
          if (r.url.path == '/visits/20/reject') states[20] = -1;
          return switch (r.url.path) {
            '/auth/login' => jsonResponse(loginJson('DOCTOR')),
            '/auth/me' => jsonResponse({'account': accountJson('DOCTOR')}),
            '/doctor/pending-count' => jsonResponse({
              'count': states.values.where((state) => state == 0).length,
            }),
            '/doctor/list-appointments/829' => jsonResponse([
              for (final id in states.keys) visit(id)['appointment'],
            ]),
            '/doctor/clinic-shifts' => jsonResponse({
              'days': [],
              'assignments': [],
            }),
            '/visits/19' ||
            '/visits/19/check-in' ||
            '/visits/19/start' ||
            '/visits/19/confirm' ||
            '/visits/19/complete' => jsonResponse(visit(19)),
            '/visits/20' || '/visits/20/reject' => jsonResponse(visit(20)),
            _ => jsonResponse({}, 404),
          };
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await tester.pumpWidget(const MaterialApp(home: DoctorMainScreen()));
      await tester.pumpAndSettle();
      final badge = find.byKey(const ValueKey('doctor-pending-badge'));
      final filter = find.byKey(const ValueKey('doctor-schedule-status'));
      final today = find.byKey(const ValueKey('doctor-schedule-today'));
      String selected() =>
          (tester.widget<DropdownButton>(filter).value as Enum).name;
      Future<void> chooseStatus(String label) async {
        await tester.tap(filter);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      expect(find.text('2 lịch chờ duyệt'), findsOneWidget);
      expect(tester.widget<Badge>(badge).isLabelVisible, isTrue);
      await visibleTap(tester, find.widgetWithText(FilledButton, 'Ca làm'));
      await tester.pumpAndSettle();
      expect(find.text('Ca của tôi'), findsOneWidget);
      await tester.tap(find.text('Lịch hẹn'));
      await tester.pumpAndSettle();
      await tester.tap(today);
      await tester.pumpAndSettle();
      await chooseStatus('Đã khám');
      expect(selected(), 'completed');
      await tester.tap(find.text('Trang chủ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Danh sách chờ duyệt'));
      await tester.pumpAndSettle();
      expect(find.text('Lịch hẹn của tôi'), findsOneWidget);
      expect(selected(), 'pending');
      expect(tester.widget<ChoiceChip>(today).selected, isFalse);
      await tester.tap(today);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('doctor-appointment-19')));
      await tester.pumpAndSettle();
      await visibleTap(tester, find.text('Xác nhận lịch'));
      expect(states[19], 1);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(selected(), 'pending');
      expect(tester.widget<ChoiceChip>(today).selected, isTrue);
      expect(find.byKey(const ValueKey('doctor-appointment-19')), findsNothing);
      expect(
        find.descendant(of: badge, matching: find.text('1')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('doctor-appointment-20')));
      await tester.pumpAndSettle();
      await visibleTap(tester, find.text('Từ chối và ghi lý do'));
      await tester.enterText(find.byType(TextField).last, 'Lý do tổng hợp');
      await tester.tap(find.text('Xác nhận từ chối'));
      await tester.pumpAndSettle();
      expect(states[20], -1);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(selected(), 'pending');
      expect(tester.widget<ChoiceChip>(today).selected, isTrue);
      expect(find.text('Không có lịch hẹn phù hợp.'), findsOneWidget);
      await chooseStatus('Từ chối');
      expect(
        find.byKey(const ValueKey('doctor-appointment-20')),
        findsOneWidget,
      );
      await tester.tap(find.text('Trang chủ'));
      await tester.pumpAndSettle();
      expect(find.text('0 lịch chờ duyệt'), findsOneWidget);
      expect(tester.widget<Badge>(badge).isLabelVisible, isFalse);
      expect(find.textContaining('Đã xác nhận'), findsOneWidget);
      await visibleTap(tester, find.text('Fixture Visit 19'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lịch hẹn'));
      await tester.pumpAndSettle();
      expect(selected(), 'rejected');
      await chooseStatus('Đã xác nhận');
      await tester.tap(find.byKey(const ValueKey('doctor-appointment-19')));
      await tester.pumpAndSettle();
      await visibleTap(tester, find.text('Tiếp nhận bệnh nhân'));
      await visibleTap(tester, find.text('Bắt đầu khám'));
      for (final field in ['observations', 'conclusion', 'instructions']) {
        final input = find.byKey(ValueKey('visit-$field'));
        await tester.ensureVisible(input);
        await tester.pumpAndSettle();
        await tester.enterText(input, 'Nội dung tổng hợp');
      }
      await visibleTap(tester, find.text('Hoàn tất lượt khám'));
      await tester.tap(find.text('Hoàn tất và khóa'));
      await tester.pumpAndSettle();
      expect(states[19], 2);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(selected(), 'confirmed');
      expect(tester.widget<ChoiceChip>(today).selected, isTrue);
      expect(find.text('Không có lịch hẹn phù hợp.'), findsOneWidget);
      await chooseStatus('Đã khám');
      expect(
        find.byKey(const ValueKey('doctor-appointment-19')),
        findsOneWidget,
      );
      await tester.tap(find.text('Trang chủ'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có lượt khám sắp tới.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      ApiService.notificationCount.dispose();
      auth.dispose();
    },
  );

  testWidgets(
    'stale draft keeps text and needs explicit refresh then explicit resubmit',
    (tester) async {
      var posts = 0, changed = false;
      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (r) async {
          if (r.url.path == '/auth/login')
            return jsonResponse(loginJson('DOCTOR'));
          if (r.url.path == '/auth/me')
            return jsonResponse({'account': accountJson('DOCTOR')});
          if (r.method == 'POST') {
            posts++;
            final body = jsonDecode(r.body);
            if (posts == 1) {
              changed = true;
              expect(body['expectedRevision'], 1);
              return jsonResponse({
                'code': 'STALE_APPOINTMENT',
                'message': 'untrusted server detail',
              }, 409);
            }
            expect(body['expectedRevision'], 2);
            expect(body['observations'], 'Ghi nhận giữ nguyên');
            return jsonResponse(
              visitJson(
                revision: 3,
                encounter: {
                  'observations': body['observations'],
                  'conclusion': '',
                  'instructions': '',
                  'finalizedAt': null,
                },
              ),
            );
          }
          return jsonResponse(visitJson(revision: changed ? 2 : 1));
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await tester.pumpWidget(
        const MaterialApp(
          home: VisitDetailScreen(appointmentId: 19, isDoctor: true),
        ),
      );
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('visit-observations'));
      await tester.ensureVisible(input);
      await tester.pumpAndSettle();
      await tester.enterText(input, 'Ghi nhận giữ nguyên');
      await visibleTap(tester, find.text('Lưu nháp'));
      expect(posts, 1);
      await visibleTap(
        tester,
        find.text('Tải lại trạng thái, giữ nội dung đang nhập'),
      );
      expect(posts, 1);
      expect(find.text('Ghi nhận giữ nguyên'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Lưu nháp'),
            )
            .onPressed,
        isNull,
      );
      await visibleTap(
        tester,
        find.text('Đã đối chiếu, giữ nội dung đang nhập'),
      );
      expect(posts, 1);
      await visibleTap(tester, find.text('Lưu nháp'));
      expect(posts, 2);
      await tester.pumpWidget(const SizedBox());
      await auth.logout();
      auth.dispose();
    },
  );
  testWidgets(
    'result viewer uses protected result endpoint and clears bytes on logout',
    (tester) async {
      var saved = false, loaded = false;
      final auth = mockAuth(
        handler: (r) async {
          if (r.url.path == '/auth/login')
            return jsonResponse(loginJson('PATIENT'));
          if (r.url.path == '/auth/me')
            return jsonResponse({'account': accountJson('PATIENT')});
          expect(r.url.path, '/visits/19/result-pdf');
          expect(r.url.queryParameters, isEmpty);
          expect(r.headers['Authorization'], startsWith('Bearer '));
          loaded = true;
          return http.Response(
            '%PDF-synthetic-result',
            200,
            headers: {'content-type': 'application/pdf'},
          );
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await tester.pumpWidget(
        MaterialApp(
          home: AppointmentPdfScreen(
            appointmentId: 19,
            result: true,
            render: (_) => const Text('Synthetic result pages'),
            save: (_, _) async {
              saved = true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(loaded, true);
      expect(saved, false);
      expect(find.text('Phiếu kết quả khám'), findsOneWidget);
      expect(find.text('Synthetic result pages'), findsOneWidget);
      await tester.tap(find.text('Lưu PDF vào thiết bị'));
      await tester.pumpAndSettle();
      expect(saved, true);
      await auth.logout();
      await tester.pumpAndSettle();
      expect(find.text('Synthetic result pages'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      auth.dispose();
    },
  );
  testWidgets(
    'Doctor saves/reopens draft with expectedRevision and finalizes only after explicit confirmation',
    (tester) async {
      var revision = 1, state = 1;
      Map<String, dynamic>? saved;
      final bodies = <Map<String, dynamic>>[];
      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (r) async {
          if (r.url.path == '/auth/login')
            return jsonResponse(loginJson('DOCTOR'));
          if (r.url.path == '/auth/me')
            return jsonResponse({'account': accountJson('DOCTOR')});
          if (r.method == 'POST') {
            final body = Map<String, dynamic>.from(jsonDecode(r.body));
            bodies.add(body);
            expect(body['expectedRevision'], revision);
            revision++;
            saved = {
              'observations': body['observations'],
              'conclusion': body['conclusion'],
              'instructions': body['instructions'],
              'finalizedAt': r.url.path.endsWith('complete')
                  ? '2026-10-26T12:00:00Z'
                  : null,
            };
            if (r.url.path.endsWith('complete')) state = 2;
          }
          final visit = visitJson(
            state: state,
            revision: revision,
            encounter: saved,
          );
          if (state == 2) {
            visit['followupAppointments'] = [
              {
                'id': 20,
                'doctorName': 'BS Test',
                'apTime': '2026-12-31T17:15:00Z',
                'confirmCondition': 0,
              },
            ];
          }
          return jsonResponse(visit);
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await tester.pumpWidget(
        const MaterialApp(
          home: VisitDetailScreen(appointmentId: 19, isDoctor: true),
        ),
      );
      await tester.pumpAndSettle();
      for (final entry in {
        'visit-observations': 'Ghi nhận riêng',
        'visit-conclusion': 'Kết luận riêng',
        'visit-instructions': 'Lời dặn riêng',
      }.entries) {
        final f = find.byKey(ValueKey(entry.key));
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.enterText(f, entry.value);
      }
      await visibleTap(tester, find.text('Lưu nháp'));
      expect(bodies.length, 1);
      expect(state, 1);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        const MaterialApp(
          home: VisitDetailScreen(appointmentId: 19, isDoctor: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ghi nhận riêng'), findsOneWidget);
      await visibleTap(tester, find.text('Hoàn tất lượt khám'));
      expect(state, 1);
      expect(bodies.length, 1);
      await tester.tap(find.text('Hoàn tất và khóa'));
      await tester.pumpAndSettle();
      expect(state, 2);
      expect(bodies.length, 2);
      expect(find.byKey(const ValueKey('visit-observations')), findsNothing);
      expect(find.text('Lưu nháp'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Xem kết quả khám'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Xem kết quả khám'), findsOneWidget);
      final childTime = find.text('BS Test · 00:15 ngày 01/01/2027');
      await tester.scrollUntilVisible(
        childTime,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(childTime, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await auth.logout();
      auth.dispose();
    },
  );
  testWidgets(
    'pending rejects with reason, does not show encounter completion, keeps original Patient reason',
    (tester) async {
      String? reason;
      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (r) async {
          if (r.url.path == '/auth/login')
            return jsonResponse(loginJson('DOCTOR'));
          if (r.url.path == '/auth/me')
            return jsonResponse({'account': accountJson('DOCTOR')});
          if (r.url.path.endsWith('/reject'))
            reason = jsonDecode(r.body)['reason'];
          return jsonResponse(
            visitJson(
              state: reason == null ? 0 : -1,
              events: reason == null
                  ? []
                  : [
                      {'action': 'REJECTED', 'reason': reason},
                    ],
            ),
          );
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await tester.pumpWidget(
        const MaterialApp(
          home: VisitDetailScreen(appointmentId: 19, isDoctor: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Hoàn tất lượt khám'), findsNothing);
      await visibleTap(tester, find.text('Từ chối và ghi lý do'));
      await tester.tap(find.text('Xác nhận từ chối'));
      await tester.pumpAndSettle();
      expect(reason, isNull);
      await tester.enterText(find.byType(TextField).last, 'Lý do tổng hợp');
      await tester.tap(find.text('Xác nhận từ chối'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(reason, 'Lý do tổng hợp');
      expect(
        find.textContaining('Ghi chú thêm: Lý do bệnh nhân'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await auth.logout();
      auth.dispose();
    },
  );
  testWidgets(
    'Patient sees no draft controls and notification opens exact visit with persisted read call',
    (tester) async {
      var read = false;
      final auth = mockAuth(
        handler: (r) async {
          if (r.url.path == '/auth/login')
            return jsonResponse(loginJson('PATIENT'));
          if (r.url.path == '/auth/me')
            return jsonResponse({'account': accountJson('PATIENT')});
          if (r.url.path == '/notifications/42/read') {
            read = true;
            return jsonResponse({'id': 42, 'readAt': '2026-10-26T12:00:00Z'});
          }
          if (r.url.path == '/notifications/unread-count')
            return jsonResponse({'count': read ? 0 : 1});
          if (r.url.path == '/notifications')
            return jsonResponse([
              {
                'id': 42,
                'appointmentId': 19,
                'type': 'CONFIRMED',
                'readAt': read ? '2026-10-26T12:00:00Z' : null,
              },
            ]);
          expect(r.url.path, '/visits/19');
          return jsonResponse(visitJson());
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await tester.pumpWidget(const MaterialApp(home: NotificationsScreen()));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('notification-42')),
          matching: find.textContaining('Chưa đọc'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Bác sĩ đã xác nhận lịch'));
      await tester.pumpAndSettle();
      expect(read, true);
      expect(find.text('Mã lịch #19'), findsOneWidget);
      expect(find.text('Lưu nháp'), findsNothing);
      expect(find.text('Xác nhận lịch'), findsNothing);
      expect(find.text('Xem kết quả khám'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('Đã đọc'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await auth.logout();
      auth.dispose();
    },
  );
}
