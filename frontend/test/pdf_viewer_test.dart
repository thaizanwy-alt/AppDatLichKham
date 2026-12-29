import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/widgets/appointment_pdf_screen.dart';
import 'package:frontend/services/api_client.dart';

void main() {
  testWidgets(
    'viewer retries failed authenticated load, save cancellation/failure stays on pages, Back returns',
    (tester) async {
      var loads = 0, saves = 0;
      final bytes = Uint8List.fromList('%PDF-synthetic'.codeUnits);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AppointmentPdfScreen(
                      appointmentId: 19,
                      load: (id) async {
                        expect(id, 19);
                        loads++;
                        if (loads == 1)
                          throw const ApiFailure(
                            ApiFailureKind.network,
                            'Mất kết nối tổng hợp',
                          );
                        return bytes;
                      },
                      render: (data) {
                        expect(data, same(bytes));
                        return const Text('Synthetic pages');
                      },
                      save: (id, data) async {
                        expect(data, same(bytes));
                        saves++;
                        if (saves == 1) throw StateError('synthetic failure');
                      },
                    ),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Mất kết nối tổng hợp'), findsOneWidget);
      expect(saves, 0);
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic pages'), findsOneWidget);
      await tester.tap(find.text('Lưu PDF vào thiết bị'));
      await tester.pumpAndSettle();
      expect(
        find.text('Chưa lưu được PDF. Bạn có thể thử lại.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Lưu PDF vào thiết bị'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic pages'), findsOneWidget);
      expect(loads, 2);
      expect(saves, 2);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
    },
  );
}
