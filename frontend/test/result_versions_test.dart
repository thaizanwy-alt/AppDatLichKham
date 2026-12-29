import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:frontend/widgets/result_versions.dart';

void main() {
  test('Vietnam issue time crosses midnight', () {
    expect(issueTime('2026-12-24T18:05:00Z'), '25/12/2026 · 01:05');
  });
  testWidgets('Correction requires change, reason and review, guards back', (
    t,
  ) async {
    t.view.physicalSize = const Size(340, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(1.5)),
          child: child!,
        ),
        home: const CorrectResult(5, 2, {
          'version': 1,
          'observations': 'Ghi nhận',
          'conclusion': 'Ban đầu',
          'instructions': 'Dặn',
        }),
      ),
    );
    Future<void> submit() async {
      final b = find.text('So sánh trước khi lưu');
      await t.scrollUntilVisible(
        b,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.ensureVisible(b);
      await t.pumpAndSettle();
      await t.tap(b);
      await t.pumpAndSettle();
    }

    await submit();
    expect(find.text('Nội dung chưa thay đổi.'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Kết luận'), 'Mới');
    await submit();
    expect(find.textContaining('Nhập đủ'), findsOneWidget);
    await t.enterText(
      find.widgetWithText(TextField, 'Lý do đính chính (nội bộ) *'),
      'Cập nhật',
    );
    await submit();
    expect(find.textContaining('giữ nguyên V1'), findsOneWidget);
    await t.tap(find.text('Quay lại'));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Bỏ thay đổi chưa lưu?'), findsOneWidget);
  });
}
