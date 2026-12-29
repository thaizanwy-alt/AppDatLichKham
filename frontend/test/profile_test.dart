import 'booking_selector_test.dart' show availabilityJson;
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/models/patient_model.dart';
import 'package:frontend/models/profile_policy.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/widgets/clinic_text_field.dart';
import 'package:frontend/views/patient/widgets/edit_profile_screen.dart';
import 'package:frontend/views/patient/appointment_dashboard_screen.dart'
    as dashboard;
import 'auth_test_support.dart';

final policy = Map<String, dynamic>.from(
  jsonDecode(File('test/fixtures/profile_policy.json').readAsStringSync()),
);
Map<String, dynamic> patientJson({bool ready = true}) => {
  'id': 731,
  'name': 'Nguyễn Thị Tổng Hợp',
  'birthDate': '2000-01-02',
  'age': 99,
  'gender': 'female',
  'phone': '0900000000',
  'address': ready ? 'Đường Lê Lợi, địa chỉ tổng hợp' : '',
  'cccd': null,
  'bhyt': null,
  'hasBhyt': null,
  'profilePolicy': policy,
  'bookingReadiness': {
    'complete': ready,
    'fields': ready
        ? []
        : [
            {'field': 'address'},
          ],
  },
};
Map<String, dynamic> loginJson() => {
  'accessToken': syntheticToken(
    DateTime.now().add(const Duration(minutes: 15)),
  ),
  'tokenType': 'Bearer',
  'expiresIn': 900,
  'account': accountJson('PATIENT'),
};
void main() {
  test(
    'Patient calendar DOB and derived age ignore stale backend/client age',
    () {
      final p = Patient.fromJson(patientJson());
      expect(p.age, isNot(99));
      expect(p.birthDate, DateTime(2000, 1, 2));
      expect(Patient.fromJson({...patientJson(), 'birthDate': null}).age, null);
      expect(
        ageFromBirthDate(DateTime(2000, 10, 26), today: DateTime(2026, 10, 25)),
        25,
      );
      expect(() => profileBirthDate('2026-02-30'), throwsFormatException);
      expect(p.hasBhyt, null);
      expect(p.gender, Gender.female);
    },
  );
  test(
    'server policy accepts Vietnamese Unicode/combining marks and optional CCCD/insurance',
    () {
      final p = ProfilePolicy(policy);
      expect(p.validate('name', 'Nguyễn Thị Tổng Hợp'), null);
      expect(p.validate('address', 'Đường Lê Lợi'), null);
      expect(p.validate('cccd', ''), null);
      expect(p.validate('bhyt', '', hasBhyt: false), null);
      expect(p.validate('bhyt', '', hasBhyt: true), isNotNull);
      expect(p.validate('bhyt', '1234567890', hasBhyt: true), null);
      expect(p.validate('phone', 'abc'), isNotNull);
      expect(p.validate('cccd', '123'), isNotNull);
    },
  );
  testWidgets(
    'free text preserves composing/selection, mid-sentence editing, delete and Unicode paste',
    (tester) async {
      final c = TextEditingController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ClinicTextField(controller: c, maxLength: 100)),
        ),
      );
      await tester.showKeyboard(find.byType(TextField));
      const composing = TextEditingValue(
        text: 'Tiếng Việt',
        selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 0, end: 5),
      );
      tester.testTextInput.updateEditingValue(composing);
      await tester.pump();
      expect(c.value, composing);
      const middle = TextEditingValue(
        text: 'Ghi chú: đau đầu',
        selection: TextSelection.collapsed(offset: 6),
        composing: TextRange(start: 4, end: 7),
      );
      tester.testTextInput.updateEditingValue(middle);
      await tester.pump();
      expect(c.value, middle);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'Ghi chú: đau',
          selection: TextSelection.collapsed(offset: 12),
        ),
      );
      await tester.pump();
      expect(c.text, 'Ghi chú: đau');
      await tester.enterText(
        find.byType(TextField),
        'Địa chỉ tổng hợp — tiếng Việt có dấu',
      );
      expect(c.text, 'Địa chỉ tổng hợp — tiếng Việt có dấu');
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets('length limit waits until composition ends', (tester) async {
    final c = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ClinicTextField(controller: c, maxLength: 1)),
      ),
    );
    await tester.showKeyboard(find.byType(TextField));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'ee',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      ),
    );
    await tester.pump();
    expect(c.text, 'ee');
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'ế',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    await tester.pump();
    expect(c.text, 'ế');
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets(
    'profile controller, focus and composing survive keyboard rebuild',
    (tester) async {
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        MaterialApp(
          home: EditProfileScreen(patient: Patient.fromJson(patientJson())),
        ),
      );
      expect(find.text('02/01/2000'), findsOneWidget);
      expect(find.text('2000-01-02'), findsNothing);
      final name = find.descendant(
        of: find.byKey(const ValueKey('profile-name')),
        matching: find.byType(TextField),
      );
      await tester.showKeyboard(name);
      final before = tester.widget<TextField>(name);
      expect(before.autocorrect, false);
      const value = TextEditingValue(
        text: 'Nguyễn Thị Tổng Hợp',
        selection: TextSelection.collapsed(offset: 6),
        composing: TextRange(start: 0, end: 8),
      );
      tester.testTextInput.updateEditingValue(value);
      await tester.pump();
      tester.testTextInput.log.clear();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      tester.element(find.byType(EditProfileScreen)).markNeedsBuild();
      await tester.pump();
      tester.state<FormState>(find.byType(Form)).validate();
      await tester.pump();
      final after = tester.widget<TextField>(name);
      expect(identical(before.controller, after.controller), true);
      expect(identical(before.focusNode, after.focusNode), true);
      expect(after.focusNode!.hasFocus, true);
      expect(after.controller!.value, value);
      expect(
        tester.testTextInput.log.where(
          (m) => [
            'TextInput.setClient',
            'TextInput.clearClient',
            'TextInput.hide',
          ].contains(m.method),
        ),
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final taken in [false, true]) {
    testWidgets(
      'missing profile returns to preserved booking draft after save, never auto-books (slot taken=$taken)',
      (tester) async {
        var ready = false, creates = 0;
        Map<String, dynamic>? saved, booking;
        final auth = mockAuth(
          handler: (r) async {
            if (r.url.path == '/auth/login') return jsonResponse(loginJson());
            if (r.url.path == '/auth/me')
              return jsonResponse({'account': accountJson('PATIENT')});
            if (r.url.path == '/patient/731' && r.method == 'PATCH') {
              saved = Map<String, dynamic>.from(jsonDecode(r.body));
              ready = true;
              return jsonResponse(patientJson());
            }
            if (r.url.path == '/patient/731')
              return jsonResponse(patientJson(ready: ready));
            if (r.url.path == '/patient/time-slots')
              return jsonResponse(['08:00', '08:15']);
            if (r.url.path == '/patient/availability')
              return jsonResponse(
                availabilityJson(r.url.queryParameters['date']!),
              );
            if (r.url.path == '/patient/available-doctors')
              return jsonResponse([
                {'id': 71, 'name': 'Bác sĩ Tổng Hợp'},
              ]);
            if (r.url.path == '/patient/create-appointment') {
              creates++;
              booking = Map<String, dynamic>.from(jsonDecode(r.body));
              if (taken)
                return jsonResponse({'code': 'APPOINTMENT_CONFLICT'}, 409);
              return jsonResponse({'id': 19}, 201);
            }
            return jsonResponse([]);
          },
        );
        await auth.login('synthetic', 'synthetic-password');
        ApiService.configure(auth);
        await tester.pumpWidget(
          const MaterialApp(home: dashboard.AppointmentScreen()),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Đặt lịch mới'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('booking-selector')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('booking-selector')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('doctor-71')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const ValueKey('slot-71-08:00')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('slot-71-08:00')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Dùng lựa chọn này'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dùng lựa chọn này'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tiếp tục'));
        await tester.pumpAndSettle();
        final note = find.byWidgetPredicate(
          (w) => w is TextField && w.maxLines == 4,
        );
        await tester.ensureVisible(note);
        await tester.pumpAndSettle();
        await tester.enterText(
          note,
          'Triệu chứng tổng hợp: đau đầu tiếng Việt',
        );
        await tester.tap(find.text('Xem lại lịch'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Gửi yêu cầu đặt lịch'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Gửi yêu cầu đặt lịch'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Cần bổ sung hồ sơ'), findsOneWidget);
        expect(creates, 0);
        await tester.tap(find.text('Bổ sung hồ sơ'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.ensureVisible(
          find.byKey(const ValueKey('profile-address')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('profile-address')),
          'Đường Lê Lợi, địa chỉ tổng hợp',
        );
        await tester.ensureVisible(find.text('Lưu hồ sơ'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lưu hồ sơ'));
        await tester.pumpAndSettle();
        expect(saved?['cccd'], null);
        expect(saved?['hasBhyt'], null);
        expect(saved?.containsKey('age'), false);
        expect(creates, 0);
        expect(find.byType(EditProfileScreen), findsNothing);
        expect(
          find.text('Triệu chứng tổng hợp: đau đầu tiếng Việt'),
          findsOneWidget,
        );
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Gửi yêu cầu đặt lịch'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Gửi yêu cầu đặt lịch'));
        await tester.pumpAndSettle();
        expect(creates, 1);
        expect(booking?['note'], 'Triệu chứng tổng hợp: đau đầu tiếng Việt');
        expect(booking?['doctorId'], 71);
        expect((booking?['apTime'] as String).endsWith('Z'), true);
        if (taken) {
          expect(
            find.textContaining('Giờ khám không còn trống'),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('booking-selector')),
            findsOneWidget,
          );
          expect(find.text('Gửi yêu cầu đặt lịch'), findsNothing);
        }
        await auth.logout();
        auth.dispose();
      },
    );
  }
  testWidgets(
    'editing other fields preserves a legacy insurance card until declaration is explicitly changed',
    (tester) async {
      Map<String, dynamic>? saved;
      final auth = mockAuth(
        handler: (r) async {
          if (r.url.path == '/auth/login') return jsonResponse(loginJson());
          if (r.url.path == '/auth/me')
            return jsonResponse({'account': accountJson('PATIENT')});
          if (r.method == 'PATCH') {
            saved = Map<String, dynamic>.from(jsonDecode(r.body));
            return jsonResponse(patientJson());
          }
          return jsonResponse(patientJson());
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      final p = Patient.fromJson({
        ...patientJson(),
        'bhyt': '1234567890',
        'hasBhyt': null,
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => EditProfileScreen(patient: p),
                  ),
                ),
                child: const Text('Edit'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Lưu hồ sơ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu hồ sơ'));
      await tester.pumpAndSettle();
      expect(saved, isNotNull);
      expect(saved!.containsKey('hasBhyt'), false);
      expect(saved!.containsKey('bhyt'), false);
      await auth.logout();
      auth.dispose();
    },
  );
}
