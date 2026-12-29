import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:frontend/models/appointment_model.dart';
import 'package:frontend/models/booking_time.dart';
import 'package:frontend/services/api_client.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/healthcare_api.dart';
import 'package:frontend/widgets/booking_actions.dart';
import 'package:frontend/views/doctor/doctor_schedule_screen.dart';
import 'auth_test_support.dart';

void main() {
  test('follow-up displays day/month/year without timezone conversion', () {
    expect(clinicDateLabel('2027-01-01'), '01/01/2027');
  });
  Appointment appointment({int status = 1}) => Appointment(id: 19, doctorId: 71, canCancel: status==1, canReschedule: status==1,
    apTime: DateTime.now().toUtc().add(const Duration(days: 2)), address: 'Synthetic clinic',
    confirmCondition: status, doctorName: 'Synthetic Doctor');
  test('Vietnam display and encoding preserve midnight/day boundaries regardless local timezone', () {
    expect(bookingInstant(DateTime(2027,1,1),'07:15'), '2027-01-01T00:15:00.000Z');
    final vn = clinicTime(DateTime.parse('2026-12-31T18:00:00Z'));
    expect([vn.year,vn.month,vn.day,vn.hour],[2027,1,1,1]);
  });
  test('completed, missed, rejected and cancelled have distinct labels/actions', () {
    expect([2,3,-1,-2].map(appointmentStatus).toSet().length,4);
    for (final status in [2,3,-1,-2]) { expect(canChangeAppointment(status,appointment().apTime),false); }
    expect(canChangeAppointment(4,appointment().apTime),true);
  });
  test('booking APIs use verified identity, bearer and own edit exclusion', () async {
    final requests = <http.Request>[];
    final auth = mockAuth(handler: (r) async {
      if (r.url.path == '/auth/me') return jsonResponse({'account':accountJson('PATIENT')});
      requests.add(r);
      if (r.url.path == '/auth/login') return jsonResponse({'accessToken':syntheticToken(DateTime.now().add(const Duration(minutes:15))), 'tokenType':'Bearer','expiresIn':900,'account':accountJson('PATIENT')});
      return jsonResponse([]);
    });
    addTearDown(auth.dispose); await auth.login('synthetic','synthetic-password');
    final api = HealthcareApi(auth);
    await api.availableDoctors('2027-01-01T00:00:00Z',excludeAppointmentId:19);
    await api.updateBooking(19,{'apTime':'2027-01-01T00:00:00Z','doctorId':71});
    await api.cancelBooking(19);
    expect(requests.skip(1).every((r)=>r.headers['Authorization']?.startsWith('Bearer ') ?? false),true);
    expect(requests[1].url.queryParameters['excludeAppointmentId'],'19');
    expect(requests[2].method,'PUT'); expect(requests[3].url.path,'/patient/cancel-appointment/19');
  });
  test('booking conflict uses safe domain message and never raw server text', () async {
    final auth = mockAuth(handler: (_) async => jsonResponse({'code':'APPOINTMENT_CONFLICT','message':'sensitive SQL'},409));
    addTearDown(auth.dispose); auth.api.token = () => 'synthetic';
    await expectLater(auth.api.json('POST','/patient/create-appointment'),throwsA(isA<ApiFailure>().having((e)=>e.message,'message',contains('trùng')).having((e)=>e.message,'no raw body',isNot(contains('sensitive')))));
  });
  testWidgets('ended appointments do not show change/cancel controls', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: BookingActions(appointment:appointment(status:-2),onChanged:() async {}))));
    expect(find.text('Đổi lịch'),findsNothing); expect(find.text('Hủy lịch'),findsNothing);
  });
  testWidgets('cancel waits for confirmation, blocks duplicate submit and reloads only after success', (tester) async {
    final pending = Completer<http.Response>(); var calls = 0, reloads = 0;
    final session = mockAuth(handler: (r) async {
      if(r.url.path=='/auth/me') return jsonResponse({'account':accountJson('PATIENT')});
      if(r.url.path=='/auth/login') return jsonResponse({'accessToken':syntheticToken(DateTime.now().add(const Duration(minutes:15))),'tokenType':'Bearer','expiresIn':900,'account':accountJson('PATIENT')});
      calls++; return pending.future;
    });
    await session.login('synthetic','synthetic-password'); ApiService.configure(session);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: BookingActions(appointment:appointment(),onChanged:() async { reloads++; }))));
    await tester.tap(find.text('Hủy lịch')); await tester.pumpAndSettle(); expect(calls,0);
    await tester.tap(find.text('Xác nhận hủy')); await tester.pump(); await tester.pump(const Duration(milliseconds:300));
    expect(calls,1); expect(reloads,0); expect(find.text('Đang xử lý…'),findsOneWidget);
    pending.complete(jsonResponse({'confirmCondition':-2})); await tester.pumpAndSettle(); expect(reloads,1);
    await session.logout(); session.dispose();
  });
  testWidgets('Doctor filters Vietnam today and status, showing linked follow-up', (tester) async {
    final auth=mockAuth(role:'DOCTOR',handler:(r) async {
      if(r.url.path=='/auth/me') return jsonResponse({'account':accountJson('DOCTOR')});
      if(r.url.path=='/auth/login') return jsonResponse({'accessToken':syntheticToken(DateTime.now().add(const Duration(minutes:15))),'tokenType':'Bearer','expiresIn':900,'account':accountJson('DOCTOR')});
      return jsonResponse([
        {'id':19,'cancelSource':'SELF','doctorId':829,'apTime':'2027-01-01T00:15:00Z','confirmCondition':-2,'patient':{'name':'Synthetic Cancelled Patient'}},
        {'id':20,'doctorId':829,'apTime':'2026-12-31T17:00:00Z','confirmCondition':0,'followupRecommendationId':2,'patient':{'name':'Synthetic Follow-up'}},
        {'id':21,'doctorId':829,'apTime':'2026-12-31T16:59:00Z','confirmCondition':-2,'patient':{'name':'Previous Clinic Day'}},
        {'id':22,'doctorId':830,'apTime':'2026-12-31T17:15:00Z','confirmCondition':0,'patient':{'name':'Another Doctor'}},
      ]);
    });
    await auth.login('synthetic','synthetic-password'); ApiService.configure(auth);
    await tester.pumpWidget(MaterialApp(home:DoctorScheduleScreen(now: () => DateTime.utc(2026,12,31,17,30)))); await tester.pumpAndSettle();
    expect(find.text('Giờ Việt Nam (UTC+7)'),findsOneWidget);
    expect(find.text('Chọn ngày'),findsOneWidget);
    await tester.tap(find.text('Hôm nay'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic Follow-up'),findsOneWidget);
    expect(find.text('Tái khám'),findsOneWidget);
    expect(find.textContaining('01/01/2027 · 00:00–00:15'),findsOneWidget);
    expect(find.text('Previous Clinic Day'),findsNothing);
    expect(find.text('Another Doctor'),findsNothing);
    await tester.tap(find.byKey(const ValueKey('doctor-schedule-status')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đã hủy').last);
    await tester.pumpAndSettle();
    expect(find.text('Synthetic Cancelled Patient'),findsOneWidget);
    expect(find.textContaining('01/01/2027 · 07:15–07:30'),findsOneWidget);
    expect(find.text('Bệnh nhân đã hủy'),findsOneWidget);
    expect(find.text('Tái khám'),findsNothing);
    expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('doctor-schedule-today'))).selected, isTrue);
    await tester.pumpWidget(const SizedBox());
    await auth.logout(); auth.dispose();
  });
}
