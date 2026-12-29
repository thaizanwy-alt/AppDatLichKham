import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/services/api_client.dart';
import 'package:frontend/views/admin/admin_image_research_screen.dart';
import 'package:http/testing.dart';

import 'auth_test_support.dart';

void main() {
  testWidgets('selects a synthetic sample by ID and retries a failed run', (
    tester,
  ) async {
    final paths = <String>[];
    final api = ApiClient(
      timeout: const Duration(milliseconds: 100),
      client: MockClient((request) async {
        paths.add('${request.method} ${request.url.path}');
        if (request.method == 'GET') {
          return jsonResponse({
            'samples': [
              {'id': 'synthetic-ring', 'title': 'Hình vòng tròn tổng hợp'},
            ],
          });
        }
        if (paths.length == 2) return jsonResponse({}, 503);
        await Future<void>.delayed(const Duration(seconds: 1));
        return jsonResponse({
          'sampleId': 'synthetic-ring',
          'predictedLabel': 'Psoriasis',
          'modelScores': [
            {'label': 'Tinea Corporis', 'score': 0.25},
            {'label': 'Psoriasis', 'score': 0.75},
          ],
          'previewPngBase64':
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aWZQAAAAASUVORK5CYII=',
          'checkpointVersion': 'finetune-v3-best-epoch3',
          'checkpointSha256': 'test-hash',
        });
      }),
    )..token = () => 'synthetic';
    await tester.pumpWidget(
      MaterialApp(home: AdminImageResearchScreen(api: api)),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('synthetic-ring').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chạy dự đoán'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Chưa thể chạy thử trên ảnh mẫu'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Thử lại'));
    await tester.tap(find.text('Thử lại'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('finetune-v3-best-epoch3'), 180);
    expect(find.text('Psoriasis'), findsOneWidget);
    expect(find.text('0.7500'), findsOneWidget);
    expect(find.text('finetune-v3-best-epoch3'), findsOneWidget);
    expect(paths, [
      'GET /admin/image-research/samples',
      'POST /admin/image-research/samples/synthetic-ring/predict',
      'POST /admin/image-research/samples/synthetic-ring/predict',
    ]);
  });
}
