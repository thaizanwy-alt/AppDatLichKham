import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/models/booking_time.dart';
import 'package:frontend/models/booking_availability.dart';
import 'package:frontend/services/doctor_pending_count.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/widgets/doctor_pending_badge.dart';
import 'package:frontend/widgets/booking_selector.dart';
import 'package:frontend/widgets/booking_form.dart';
import 'auth_test_support.dart';
import 'booking_selector_test.dart' show availabilityJson;

Map<String, dynamic> session(String role, int doctor) => {
  'accessToken': syntheticToken(
    DateTime.now().add(const Duration(minutes: 15)),
  ),
  'tokenType': 'Bearer',
  'expiresIn': 900,
  'account': {...accountJson(role), 'doctorId': doctor},
};
Future<void> tapVisible(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'post succeeded but response lost: reconcile exact owned slot, never resubmit',
    (t) async {
      final slot = BookingChoice(
        71,
        'Bác sĩ thử',
        DateTime(2030, 1, 1),
        '08:00',
      );
      final draft = BookingChatDraft()
        ..choice = slot
        ..note = 'Giữ ghi chú';
      int creates = 0, reads = 0, saved = 0;
      final auth = mockAuth(
        handler: (r) async {
          if (r.url.path == '/auth/login')
            return jsonResponse({
              ...session('PATIENT', 0),
              'account': accountJson('PATIENT'),
            });
          if (r.url.path == '/auth/me')
            return jsonResponse({'account': accountJson('PATIENT')});
          if (r.url.path == '/patient/731')
            return jsonResponse({
              'id': 731,
              'name': 'QA',
              'bookingReadiness': {'complete': true, 'fields': []},
            });
          if (r.url.path == '/patient/availability')
            return jsonResponse(availabilityJson('2030-01-01'));
          if (r.url.path == '/patient/create-appointment') {
            creates++;
            return jsonResponse({}, 502);
          }
          if (r.url.path == '/patient/731/appointments') {
            if (++reads == 1) return jsonResponse({}, 503);
            return jsonResponse([
              for (final id in [1, 2, 3])
                {
                  'id': id,
                  'doctorId': id == 1 ? 6 : 71,
                  'apTime': slot.instant,
                  'confirmCondition': id == 2 ? -1 : 0,
                },
            ]);
          }
          return jsonResponse([]);
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookingForm(
              chatDraft: draft,
              onSaved: () async {
                saved++;
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      for (final s in [
        'Tiếp tục',
        'Xem lại lịch',
        'Gửi yêu cầu đặt lịch',
        'Kiểm tra kết quả gửi',
      ]) {
        await t.tap(find.text(s));
        await t.pumpAndSettle();
      }
      expect(find.textContaining('Đã có lịch #3'), findsOneWidget);
      expect(draft.note, 'Giữ ghi chú');
      expect(find.text('Gửi yêu cầu đặt lịch'), findsNothing);
      await t.tap(find.text('Xem lịch đã có'));
      await t.pumpAndSettle();
      expect(creates, 1);
      expect(reads, 2);
      expect(saved, 1);
      expect(ApiService.showNewBooking.value, 3);
      await t.pumpWidget(const SizedBox());
      await auth.logout();
      auth.dispose();
    },
  );

  test(
    'Doctor list coalesces only concurrent reads in same session and revision',
    () async {
      int calls = 0;
      final release = Completer<void>();
      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (r) async {
          if (r.url.path == '/auth/login')
            return jsonResponse(session('DOCTOR', 829));
          if (r.url.path == '/auth/me')
            return jsonResponse({'account': accountJson('DOCTOR')});
          if (r.url.path == '/doctor/list-appointments/829') {
            calls++;
            await release.future;
          }
          return jsonResponse([]);
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      final a = ApiService.getDoctorAppointments(),
          b = ApiService.getDoctorAppointments();
      ApiService.appointmentChanges.value++;
      final c = ApiService.getDoctorAppointments();
      release.complete();
      await Future.wait([a, b, c]);
      expect(calls, 2);
      await ApiService.getDoctorAppointments();
      expect(calls, 3);
      await auth.logout();
      auth.dispose();
    },
  );

  test(
    'count discards old account response, error is unknown and fresh zero is authoritative',
    () async {
      var doctor = 829, failed = false, value = 12, calls = 0;
      final old = Completer<int>();
      final auth = mockAuth(
        role: 'DOCTOR',
        handler: (r) async => r.url.path == '/auth/login'
            ? jsonResponse(session('DOCTOR', doctor))
            : jsonResponse({
                'account': {...accountJson('DOCTOR'), 'doctorId': doctor},
              }),
      );
      await auth.login('synthetic', 'synthetic-password');
      final state = DoctorPendingCount(auth, () async {
        calls++;
        if (calls == 1) return old.future;
        if (failed) throw StateError('synthetic failure');
        return value;
      });
      expect(state.count, null);
      await auth.logout();
      old.complete(99);
      await Future<void>.delayed(Duration.zero);
      expect(state.count, null);
      doctor = 830;
      await auth.login('synthetic-two', 'synthetic-password');
      await Future<void>.delayed(Duration.zero);
      expect(state.count, 12);
      failed = true;
      await state.refresh();
      expect(state.count, null);
      expect(state.failed, true);
      failed = false;
      value = 0;
      await state.refresh();
      expect(state.count, 0);
      expect(state.failed, false);
      state.dispose();
      await auth.logout();
      auth.dispose();
    },
  );
  testWidgets(
    'badge shows actual pending count, hides zero and never presents an error as zero/three',
    (tester) async {
      Future<void> show(int? count, bool failed) async => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DoctorPendingBadge(count: count, failed: failed),
          ),
        ),
      );
      await show(52, false);
      expect(find.text('52'), findsOneWidget);
      await show(0, false);
      expect(
        tester
            .widget<Badge>(find.byKey(const ValueKey('doctor-pending-badge')))
            .isLabelVisible,
        false,
      );
      await show(null, true);
      expect(find.text('?'), findsOneWidget);
      expect(find.text('0'), findsNothing);
      expect(find.text('3'), findsNothing);
    },
  );
  testWidgets(
    'preferred Doctor has no auto-selected slot and inactive source does not silently switch',
    (tester) async {
      final now = clinicNow();
      final day = DateTime(now.year, now.month, now.day + 1);
      Future<Map<String, dynamic>> data(
        String date, {
        int? excludeAppointmentId,
      }) async {
        final json = availabilityJson(date);
        json['doctors'][0]['active'] = true;
        return json;
      }

      await tester.pumpWidget(
        MaterialApp(
          home: BookingSelector(
            preferredDoctorId: 71,
            onlyActiveDoctors: true,
            suggestedDay: day,
            load: data,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('doctor-71')), findsOneWidget);
      expect(find.text('Đang chọn'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Dùng lựa chọn này'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Dùng lựa chọn này'),
            )
            .onPressed,
        null,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: BookingSelector(
            preferredDoctorId: 71,
            onlyActiveDoctors: true,
            suggestedDay: day,
            load: (date, {excludeAppointmentId}) async {
              final json = availabilityJson(date);
              json['doctors'][0]['active'] = false;
              return json;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.textContaining('Bác sĩ lần trước không hoạt động'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.textContaining('Bác sĩ lần trước không hoạt động'),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'followup reuses form, preserves note, warns outside guidance and sends only recommendation/key after confirmation',
    (tester) async {
      var creates = 0, saved = 0;
      Map<String, dynamic>? body;
      final now = clinicNow(),
          from = DateTime(
            clinicNow().year,
            clinicNow().month,
            clinicNow().day + 5,
          ),
          to = DateTime(
            clinicNow().year,
            clinicNow().month,
            clinicNow().day + 6,
          );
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
              'name': 'Synthetic',
              'bookingReadiness': {'complete': true, 'fields': []},
            });
          if (r.url.path == '/patient/availability') {
            final json = availabilityJson(r.url.queryParameters['date']!);
            json['doctors'][0]['active'] = true;
            return jsonResponse(json);
          }
          if (r.url.path == '/patient/create-appointment') {
            creates++;
            body = Map<String, dynamic>.from(jsonDecode(r.body));
            return jsonResponse({'id': 100}, 201);
          }
          return jsonResponse([]);
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookingForm(
              followup: {
                'id': 8,
                'sourceAppointmentId': 19,
                'doctorId': 71,
                'fromDate': bookingDate(from),
                'toDate': bookingDate(to),
                'advice': 'Lời dặn liên kết',
              },
              onSaved: () async {
                saved++;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const ValueKey('booking-selector')));
      final day = DateTime(now.year, now.month, now.day + 1);
      await tester.tap(find.text('${day.day}/${day.month}'));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const ValueKey('slot-71-08:00')));
      await tapVisible(tester, find.text('Dùng lựa chọn này'));
      await tapVisible(tester, find.text('Tiếp tục'));
      final note = find.byWidgetPredicate(
        (w) => w is TextField && w.maxLines == 4,
      );
      await tester.ensureVisible(note);
      await tester.pumpAndSettle();
      await tester.enterText(note, 'Nội dung giữ nguyên');
      await tapVisible(tester, find.text('Xem lại lịch'));
      await tapVisible(tester, find.text('Gửi yêu cầu đặt lịch'));
      expect(find.text('Ngoài khoảng ngày đề nghị'), findsOneWidget);
      expect(creates, 0);
      await tester.tap(find.text('Chọn lại'));
      await tester.pumpAndSettle();
      expect(find.text('Nội dung giữ nguyên'), findsOneWidget);
      await tapVisible(tester, find.text('Gửi yêu cầu đặt lịch'));
      await tester.tap(find.text('Vẫn tiếp tục'));
      await tester.pumpAndSettle();
      expect(creates, 1);
      await tapVisible(tester, find.text('Xem lịch của tôi'));
      expect(saved, 1);
      expect(ApiService.showNewBooking.value, 100);
      expect(body?['followupRecommendationId'], 8);
      expect(body?['followupRequestKey'], matches(RegExp('^[a-f0-9]{32}\$')));
      expect(body!.containsKey('parentAppointmentId'), false);
      expect(body?['note'], 'Nội dung giữ nguyên');
      await tester.pumpWidget(const SizedBox());
      await auth.logout();
      auth.dispose();
    },
  );
}
