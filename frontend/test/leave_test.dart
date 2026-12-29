import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/widgets/patient_offer.dart';
import 'package:frontend/widgets/coordination_page.dart';

void main() {
  for (final active in [true, false]) {
    testWidgets('patient response on narrow screen active=$active', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final row = {
        'state': 'OPEN',
        'status': active ? 'SENT' : 'EXPIRED',
        'expires': '2099-01-01T00:00:00Z',
        'name': 'Bác sĩ có tên tiếng Việt dài',
        'previous': '2027-01-01T01:30:00Z',
        'booking': 4,
      };
      String? action;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.7)),
              child: ListView(
                children: [
                  ...offerSummary(row),
                  OfferButtons(row, () {}, (a, q) => action = a),
                ],
              ),
            ),
          ),
        ),
      );
      expect(
        find.text('Đồng ý lịch mới'),
        active ? findsOneWidget : findsNothing,
      );
      expect(stamp(row['previous']), '01/01/2027 · 08:30');
      final other = find.text('Yêu cầu lịch khác');
      await tester.ensureVisible(other);
      await tester.pumpAndSettle();
      await tester.tap(other);
      expect(action, 'other');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
