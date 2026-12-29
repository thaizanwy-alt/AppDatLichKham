import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/widgets/skin_demo.dart';
import 'package:frontend/widgets/booking_form.dart';
import 'package:frontend/services/api_service.dart';
import 'auth_test_support.dart';

const demo = {
  'researchOnly': true,
  'version': 'finetune-v3-best-epoch3',
  'ref': '12345678-abcd-4321-adab-123456789012',
  'consistent': false,
  'scores': [.4, .6],
};

void main() {
  test('Reject wrong version, nonfinite and malformed results', () {
    expect(SkinResult.parse({...demo, 'version': 'v2'}), isNull);
    expect(
      SkinResult.parse({
        ...demo,
        'scores': [double.nan, 0],
      }),
      isNull,
    );
    expect(
      SkinResult.parse({
        ...demo,
        'scores': [.2, .2],
      }),
      isNull,
    );
    expect(SkinResult.parse({...demo, 'researchOnly': false}), isNull);
  });
  test('Replacing or removing photo clears both attachment decisions', () {
    final draft = BookingChatDraft()..photo = Uint8List(1);
    for (final next in [Uint8List(2), null]) {
      draft.uploadedPhoto = 'old';
      draft.skin
        ..result = SkinResult.parse(demo, preview: true)
        ..share = true;
      draft.photo = next;
      expect(draft.skin.result, isNull);
      expect(draft.skin.share, isFalse);
      expect(draft.uploadedPhoto, isNull);
    }
  });
  testWidgets('Narrow view, explicit consent, retry, optional sharing', (
    t,
  ) async {
    var count = 0;
    final auth = mockAuth(
      handler: (r) async {
        if (r.url.path == '/auth/login') {
          return jsonResponse({
            'accessToken': syntheticToken(
              DateTime.now().add(const Duration(minutes: 15)),
            ),
            'account': accountJson('PATIENT'),
            'tokenType': 'Bearer',
            'expiresIn': 900,
          });
        }
        if (r.url.path == '/auth/me') {
          return jsonResponse({'account': accountJson('PATIENT')});
        }
        if (r.url.path == '/notifications/unread-count') {
          return jsonResponse({'count': 0});
        }
        expect(r.url.path, '/ai/skin-demo/preview');
        expect(r.url.queryParameters['consent'], 'research-v3');
        count++;
        if (count == 1) return jsonResponse({}, 503);
        return jsonResponse(demo);
      },
    );
    await auth.login('DEMO', 'synthetic');
    ApiService.configure(auth);
    final selection = SkinSelection();
    final photo = Uint8List(4);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: SingleChildScrollView(
              child: SizedBox(
                width: 320,
                child: SkinDemoPanel(
                  photo: photo,
                  selection: selection,
                  onChanged: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(count, 0);
    Future<void> tap(String label) async {
      final f = find.text(label);
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap('So sánh ảnh bằng AI');
    expect(selection.result, isNull);
    await tap('Thử lại');
    expect(count, 2);
    expect(selection.share, isFalse);
    expect(find.textContaining('không phải xác suất'), findsOneWidget);
    expect(find.textContaining('lật ngang'), findsOneWidget);
    await tap('Gửi kèm kết quả này cho bác sĩ');
    expect(selection.share, isTrue);
    await tap('Gửi kèm kết quả này cho bác sĩ');
    expect(selection.share, isFalse);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    ApiService.notificationCount.dispose();
    auth.dispose();
  });
}
