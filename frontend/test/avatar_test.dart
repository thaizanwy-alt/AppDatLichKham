import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:frontend/models/patient_model.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/widgets/patient_avatar.dart';
import 'package:frontend/views/patient/profile_screen.dart';
import 'package:frontend/views/patient/widgets/edit_profile_screen.dart';
import 'auth_test_support.dart';

final pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAACXBIWXMAAAPoAAAD6AG1e1JrAAAAEUlEQVQImWMQXPUfjhiI4wAAv7IboWGKr+QAAAAASUVORK5CYII=',
);

class PickSynthetic implements AvatarPicker {
  final Uint8List? value;
  PickSynthetic(this.value);
  @override
  Future<Uint8List?> choose() async => value;
}

Map<String, dynamic> profile({bool? insurance, String avatar = ''}) => {
  'id': 731,
  'name': 'Nguyễn Thị Tổng Hợp Có Tên Dài Để Kiểm Thử',
  'birthDate': '2000-01-02',
  'gender': 'female',
  'phone': '0900000000',
  'address': 'Địa chỉ tổng hợp dùng để kiểm thử bố cục trên màn hình nhỏ',
  'email': 'synthetic@example.test',
  'cccd': '',
  'hasBhyt': insurance,
  'bhyt': insurance == true ? '1234567890' : '',
  'avatar': avatar,
  'profilePolicy': jsonDecode(
    File('test/fixtures/profile_policy.json').readAsStringSync(),
  ),
};
void main() {
  testWidgets(
    'text form cannot save or close while avatar choice/save is pending',
    (tester) async {
      final auth = mockAuth();
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await tester.pumpWidget(
        MaterialApp(
          home: EditProfileScreen(
            patient: Patient.fromJson(profile()),
            avatarPicker: PickSynthetic(pixel),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Lưu hồ sơ'),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.byKey(const ValueKey('choose-avatar')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Đang xử lý ảnh…'),
            )
            .onPressed,
        isNull,
      );
      expect(
        find.byWidgetPredicate((w) => w is PopScope && !w.canPop),
        findsOneWidget,
      );
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Lưu hồ sơ'),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const ValueKey('profile-name')),
                matching: find.byType(TextField),
              ),
            )
            .controller!
            .text,
        profile()['name'],
      );
      await tester.pumpWidget(const SizedBox());
      await auth.logout();
      auth.dispose();
    },
  );
  testWidgets(
    'profile wraps at small width/large text; insurance has three distinct states',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final insurance in <bool?>[null, false, true]) {
        final auth = mockAuth(
          handler: (r) async {
            if (r.url.path == '/auth/me')
              return jsonResponse({'account': accountJson('PATIENT')});
            if (r.url.path == '/auth/login')
              return jsonResponse({
                'accessToken': syntheticToken(
                  DateTime.now().add(const Duration(minutes: 15)),
                ),
                'expiresIn': 900,
                'tokenType': 'Bearer',
                'account': accountJson('PATIENT'),
              });
            return jsonResponse(profile(insurance: insurance));
          },
        );
        await auth.login('synthetic', 'synthetic-password');
        ApiService.configure(auth);
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(3)),
              child: child!,
            ),
            home: const ProfileScreen(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Hồ sơ cá nhân'), findsOneWidget);
        expect(
          tester.getRect(find.text('Hồ sơ cá nhân')).bottom,
          lessThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom),
        );
        expect(find.byIcon(Icons.person), findsOneWidget);
        await tester.scrollUntilVisible(find.text('02/01/2000'), 250);
        expect(find.text('02/01/2000'), findsOneWidget);
        final label = insurance == null
            ? 'Chưa khai báo'
            : insurance
            ? 'Có BHYT'
            : 'Không có BHYT';
        await tester.scrollUntilVisible(find.text(label), 250);
        expect(find.text(label), findsOneWidget);
        if (insurance == true) {
          await tester.scrollUntilVisible(find.text('Mã thẻ BHYT'), 150);
          expect(find.text('1234567890'), findsOneWidget);
        } else {
          expect(find.text('Mã thẻ BHYT'), findsNothing);
        }
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('profile-logout')),
          200,
        );
        expect(find.text('Đăng xuất'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const ValueKey('profile-logout'))),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('profile-logout')));
        await tester.pumpAndSettle();
        expect(auth.hasSession, false);
        await tester.pumpWidget(const SizedBox());
        auth.dispose();
      }
    },
  );
  testWidgets(
    'avatar selection cancel does not upload; save uses auth multipart and survives reopening',
    (tester) async {
      var uploads = 0, reads = 0, reference = '';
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
          if (r.method == 'POST' && r.url.path == '/patient/731/avatar') {
            uploads++;
            expect(r.headers['authorization'], startsWith('Bearer '));
            expect(
              r.headers['content-type'],
              startsWith('multipart/form-data;'),
            );
            reference = '/patient/731/avatar/${'a' * 32}.jpg';
            return jsonResponse(profile(avatar: reference), 201);
          }
          if (r.url.path == reference && reference.isNotEmpty) {
            reads++;
            return http.Response.bytes(
              pixel,
              200,
              headers: {'content-type': 'image/jpeg'},
            );
          }
          return jsonResponse(profile(avatar: reference));
        },
      );
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      await tester.pumpWidget(
        MaterialApp(home: ProfileScreen(avatarPicker: PickSynthetic(pixel))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('choose-avatar')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Ảnh đại diện mới'), findsOneWidget);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(uploads, 0);
      await tester.tap(find.byKey(const ValueKey('choose-avatar')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Lưu ảnh'));
      await tester.pumpAndSettle();
      expect(uploads, 1);
      expect(reads, 1);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(
        await ApiService.getAvatar('https://example.test/untrusted.jpg'),
        null,
      );
      await tester.pumpWidget(const SizedBox());
      await auth.logout();
      auth.dispose();
    },
  );
  testWidgets(
    'picker cancellation and image read errors retain fallback without upload',
    (tester) async {
      final auth = mockAuth();
      await auth.login('synthetic', 'synthetic-password');
      ApiService.configure(auth);
      final p = Patient.fromJson(
        profile(avatar: '/patient/731/avatar/${'b' * 32}.jpg'),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AvatarEditor(
              patient: p,
              picker: PickSynthetic(null),
              onSaved: (_) => fail('No save expected'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.person), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('choose-avatar')));
      await tester.pumpAndSettle();
      expect(find.text('Ảnh đại diện mới'), findsNothing);
      expect(find.byIcon(Icons.person), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await auth.logout();
      auth.dispose();
    },
  );
}
