import 'package:frontend/models/booking_availability.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:frontend/widgets/appointment_pdf_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/auth_service.dart';
import 'package:frontend/models/booking_time.dart';
import 'package:frontend/views/patient/ai_chat_screen.dart';
import 'package:frontend/widgets/ai_report_card.dart';
import 'package:frontend/widgets/booking_form.dart';
import 'auth_test_support.dart';
import 'booking_selector_test.dart' show availabilityJson;

final pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAACXBIWXMAAAPoAAAD6AG1e1JrAAAAEUlEQVQImWMQXPUfjhiI4wAAv7IboWGKr+QAAAAASUVORK5CYII=',
);

class TestPicker extends ImagePicker {
  XFile? next;
  final sources = <ImageSource>[];
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    sources.add(source);
    return next;
  }
}

void main() {
  late AuthService auth;
  List<Map<String, dynamic>> messages = [];
  final keys = <String>[];
  bool failSend = false;
  Completer<http.Response>? lateRead;
  Future<void> setup({
    bool bookingReady = false,
    List<String>? bookingCalls,
    String? summaryMode,
    bool previewFails = false,
    bool conflictOnce = false,
    String? sampleMode,
    List<String>? summaryCalls,
    List<Map<String, dynamic>>? bookingBodies,
  }) async {
    messages = [];
    keys.clear();
    failSend = false;
    lateRead = null;
    auth = mockAuth(
      handler: (r) async {
        if (r.url.path == '/auth/login')
          return jsonResponse({
            'accessToken': syntheticToken(
              DateTime.now().add(const Duration(minutes: 15)),
            ),
            'account': accountJson('PATIENT'),
            'tokenType': 'Bearer',
            'expiresIn': 900,
          });
        if (r.url.path == '/auth/me')
          return jsonResponse({'account': accountJson('PATIENT')});
        if (r.url.path == '/notifications/unread-count')
          return jsonResponse({'count': 0});
        if (r.url.path == '/ai/capabilities')
          return jsonResponse({
            'status': 'BLOCKED',
            'text': false,
            'image': false,
            if (summaryMode != null)
              'symptomSummary': {
                'mode': summaryMode,
                if (sampleMode != null) 'sampleMode': sampleMode,
              },
          });
        if (r.url.path == '/ai/symptom-summary/cases') {
          return jsonResponse([
            {
              'id': 'thieu-moc',
              'label': 'Thiếu mốc',
              'symptoms': 'Ngứa da',
              'onset': null,
              'progression': null,
            },
          ]);
        }
        if (r.url.path == '/ai/symptom-summary/cases/thieu-moc/preview') {
          expect(jsonDecode(r.body), {'consent': true, 'provider': sampleMode});
          summaryCalls?.add(sampleMode!.toLowerCase());
          return jsonResponse({
            'symptoms': 'Ngứa da',
            'mode': sampleMode,
            'resultId': 42,
            'sourceVersion': 'a' * 64,
          });
        }
        if (r.url.path == '/ai/symptom-summary/preview') {
          summaryCalls?.add('mock');
          if (previewFails) {
            return jsonResponse({'code': 'AI_SUMMARY_UNAVAILABLE'}, 503);
          }
          return jsonResponse({
            ...jsonDecode(r.body) as Map,
            'mode': 'MOCK',
            'resultId': 42,
            'sourceVersion': 'a' * 64,
          });
        }
        if (r.url.path == '/ai/symptom-summary/results/42' &&
            r.method == 'DELETE')
          return http.Response('', 204);
        if (r.url.path == '/ai/conversations' && r.method == 'GET')
          return jsonResponse([
            {
              'id': 1,
              'title': 'Triệu chứng',
              'createdAt': '2026-10-27T01:00:00Z',
            },
          ]);
        if (r.url.path == '/ai/conversations/1' && r.method == 'GET') {
          if (lateRead != null) return lateRead!.future;
          return jsonResponse({'id': 1, 'messages': messages});
        }
        if (r.url.path.endsWith('/messages')) {
          final b = jsonDecode(r.body);
          keys.add(b['requestKey']);
          if (failSend) throw http.ClientException('offline');
          messages = [
            {
              'text': b['text'],
              'imageId': null,
              'createdAt': '2026-10-27T01:00:00Z',
              'status': 'BLOCKED',
              'assessmentId': 4,
            },
          ];
          return jsonResponse({'id': 4, 'status': 'BLOCKED'}, 201);
        }
        if (r.url.path == '/ai/assessments/4')
          return jsonResponse({
            'id': 4,
            'status': 'SUCCEEDED',
            'input': {'text': 'DEMO input'},
            'output': {
              'summary': 'UNIT ADAPTER ONLY',
              'findings': [],
              'missingInformation': [],
              'limitations': ['synthetic'],
              'labels': [],
            },
            'source': 'unit',
            'modelVersion': 'test',
          });
        if (r.url.path == '/patient/731')
          return jsonResponse({
            'id': 731,
            'name': 'DEMO',
            'bookingReadiness': {
              'complete': bookingReady,
              'fields': [
                if (!bookingReady) {'field': 'birthDate'},
              ],
            },
          });
        if (r.url.path == '/patient/availability') {
          final data = availabilityJson(r.url.queryParameters['date']!);
          data['doctors'][0]['active'] = true;
          return jsonResponse(data);
        }
        if (r.url.path == '/ai/images' && r.method == 'POST') {
          expect(r.headers['content-type'], startsWith('multipart/form-data'));
          bookingCalls?.add('upload');
          return jsonResponse({
            'id': 'b01e4212-f888-4e0e-9184-a1d33eb22cee',
          }, 201);
        }
        if (r.url.path == '/patient/create-appointment') {
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          if (summaryMode == null) {
            expect(
              body['patientImageId'],
              'b01e4212-f888-4e0e-9184-a1d33eb22cee',
            );
          }
          expect(body.containsKey('aiAssessmentId'), false);
          bookingBodies?.add(body);
          bookingCalls?.add('booking');
          if (conflictOnce) {
            conflictOnce = false;
            return jsonResponse({'code': 'APPOINTMENT_CONFLICT'}, 409);
          }
          return jsonResponse({'id': 18}, 201);
        }
        return jsonResponse([]);
      },
    );
    await auth.login('DEMO', 'synthetic');
    ApiService.configure(auth);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    ApiService.notificationCount.dispose();
    auth.dispose();
  }

  for (final (provider, mode) in [('Gemini', 'GEMINI'), ('Groq', 'GROQ')])
    testWidgets(
      '$provider sample sends ID only and editing switches to local mock',
      (t) async {
        final calls = <String>[];
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(600, 1100);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);
        await setup(summaryMode: 'MOCK', sampleMode: mode, summaryCalls: calls);
        await t.pumpWidget(const MaterialApp(home: AIChatScreen()));
        await t.pumpAndSettle();
        Future<void> tap(String label) async {
          final finder = find.text(label);
          await t.ensureVisible(finder);
          await t.tap(finder);
          await t.pumpAndSettle();
        }

        await tap('Triệu chứng khác');
        await tap('Chọn ca mẫu $provider');
        await tap('Thiếu mốc');
        expect(calls, isEmpty);
        await tap('Không gửi');
        expect(calls, isEmpty);
        await tap('Tạo bản tóm tắt mới');
        await tap('Đồng ý gửi ca mẫu');
        final caption = 'TÓM TẮT DO AI TẠO · $mode · CHỈ ĐỌC';
        expect(find.text(caption), findsOneWidget);
        expect(find.textContaining('Bắt đầu: Chưa cung cấp'), findsNWidgets(2));
        await tap('Sửa thông tin');
        await t.enterText(
          find.byKey(const ValueKey('intake-onset')),
          'Hôm qua',
        );
        await tap('Lưu chỉnh sửa');
        expect(find.text(caption), findsNothing);
        await tap('Tạo bản tóm tắt mới');
        expect(find.text('CHỈ ĐỌC · MÔ PHỎNG NỘI BỘ'), findsOneWidget);
        expect(calls, [mode.toLowerCase(), 'mock']);
        await close(t);
      },
    );

  for (final fail in [false, true]) {
    testWidgets(
      'direct symptom intake keeps original and requires confirmation fail=$fail',
      (t) async {
        final draft = BookingChatDraft();
        final calls = <String>[];
        await setup(
          summaryMode: 'MOCK',
          bookingReady: true,
          previewFails: fail,
          summaryCalls: calls,
        );
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BookingForm(chatDraft: draft, onSaved: () async {}),
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        await tap(find.byKey(const ValueKey('booking-selector')));
        final now = clinicNow();
        final day = DateTime(now.year, now.month, now.day + 1);
        await tap(find.text('${day.day}/${day.month}'));
        await tap(find.byKey(const ValueKey('doctor-71')));
        final slot = find.byKey(const ValueKey('slot-71-08:00'));
        await t.scrollUntilVisible(
          slot,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tap(slot);
        await tap(find.text('Dùng lựa chọn này'));
        await tap(find.text('Tiếp tục'));
        await tap(find.text('Thêm tóm tắt triệu chứng'));
        const field = ValueKey('intake-symptoms');
        await t.enterText(find.byKey(field), 'Ho, không sốt');
        await tap(find.text('Tạo bản xem trước'));
        expect(calls, ['mock']);
        expect(draft.intakeSource?.symptoms, 'Ho, không sốt');
        expect(draft.summaryResult, isNull);
        if (!fail) {
          await tap(find.text('Sử dụng bản tóm tắt'));
          expect(draft.summaryResult?.id, 42);
          await tap(find.text('Chỉnh sửa triệu chứng'));
        } else {
          await tap(find.text('Xem lại lời khai và tóm tắt lại'));
        }
        expect(find.text('Ho, không sốt'), findsWidgets);
        await t.enterText(find.byKey(field), 'Ho, chưa rõ');
        await tap(find.text('Tạo bản xem trước'));
        expect(draft.summaryResult, isNull);
        expect(draft.intakeSource?.symptoms, 'Ho, chưa rõ');
        if (!fail) await tap(find.text('Bỏ bản tóm tắt'));
        expect(draft.summaryResult, isNull);
        await close(t);
      },
    );
  }

  for (final scenario in [
    'attach',
    'skip',
    'error',
    'unconfigured',
    'conflict',
  ]) {
    testWidgets('symptom intake $scenario uses the shared booking form', (
      t,
    ) async {
      final bodies = <Map<String, dynamic>>[];
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(600, 1100);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final calls = <String>[];
      final picker = TestPicker()
        ..next = XFile.fromData(pixel, name: 'first.png');
      await setup(
        bookingReady: true,
        summaryMode: scenario == 'unconfigured' ? 'UNAVAILABLE' : 'MOCK',
        previewFails: scenario == 'error',
        bookingBodies: bodies,
        bookingCalls: calls,
        conflictOnce: scenario == 'conflict',
      );
      await t.pumpWidget(MaterialApp(home: AIChatScreen(picker: picker)));
      await t.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await t.ensureVisible(finder);
        await t.pumpAndSettle();
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      final attach = scenario == 'attach' || scenario == 'conflict';
      final previewAvailable = attach || scenario == 'skip';
      await tap(
        find.text(scenario == 'conflict' ? 'Bệnh da liễu' : 'Triệu chứng khác'),
      );
      if (scenario == 'conflict') {
        await tap(find.byTooltip('Chọn ảnh'));
        expect(find.byType(Image), findsOneWidget);
        picker.next = XFile.fromData(pixel, name: 'second.png');
        await tap(find.text('Thay ảnh'));
        await tap(find.text('Gỡ ảnh'));
        expect(find.byType(Image), findsNothing);
        await tap(find.text('Chọn ảnh'));
        await tap(find.text('Dùng ảnh này'));
        expect(calls, isEmpty);
      }
      if (scenario != 'unconfigured') {
        await t.enterText(
          find.byKey(const ValueKey('booking-chat-input')),
          'Ho khan tổng hợp',
        );
        await tap(find.byTooltip('Gửi'));
        await tap(find.text('Không nhớ'));
        await tap(find.text('Bỏ qua'));
        if (previewAvailable) {
          expect(find.text('CHỈ ĐỌC · MÔ PHỎNG NỘI BỘ'), findsOneWidget);
          if (attach) {
            await tap(find.text('Sửa thông tin'));
            await t.enterText(
              find.byKey(const ValueKey('intake-onset')),
              'Hai ngày trước',
            );
            await tap(find.text('Lưu chỉnh sửa'));
            expect(find.text('Bản tóm tắt của AI'), findsNothing);
            await tap(find.text('Tạo bản tóm tắt mới'));
            expect(find.textContaining('Hai ngày trước'), findsNWidgets(2));
          }
        } else {
          expect(find.text('Chưa tạo được tóm tắt'), findsOneWidget);
          expect(find.textContaining('Ho khan tổng hợp'), findsOneWidget);
        }
      } else {
        await tap(find.text('Chọn giờ khám'));
      }
      await tap(
        find.text(
          scenario == 'error'
              ? 'Tiếp tục không kèm tóm tắt'
              : 'Tiếp tục đặt lịch',
        ),
      );
      expect(find.byType(BookingForm), findsOneWidget);
      expect(find.text('Sửa tóm tắt'), findsNothing);
      await tap(find.byKey(const ValueKey('booking-selector')));
      final now = clinicNow();
      final day = DateTime(now.year, now.month, now.day + 1);
      await tap(find.text('${day.day}/${day.month}'));
      await tap(find.byKey(const ValueKey('doctor-71')));
      final slot = find.byKey(const ValueKey('slot-71-08:00'));
      await t.scrollUntilVisible(
        slot,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(slot);
      await tap(find.text('Dùng lựa chọn này'));
      await tap(find.text('Tiếp tục'));
      if (previewAvailable && !attach) await tap(find.text('Bỏ tóm tắt'));
      await tap(find.text('Xem lại lịch'));
      expect(bodies, isEmpty);
      await tap(find.text('Gửi yêu cầu đặt lịch'));
      if (scenario == 'conflict') {
        expect(find.textContaining('Giờ khám không còn trống'), findsOneWidget);
        expect(calls, ['upload', 'booking']);
        await t.pageBack();
        await t.pumpAndSettle();
        expect(find.text('Xem / thay ảnh'), findsOneWidget);
        await tap(find.text('Tiếp tục đặt lịch'));
        await tap(find.byKey(const ValueKey('booking-selector')));
        await tap(find.byKey(const ValueKey('doctor-71')));
        await t.scrollUntilVisible(
          slot,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tap(slot);
        await tap(find.text('Dùng lựa chọn này'));
        await tap(find.text('Tiếp tục'));
        await tap(find.text('Xem lại lịch'));
        await tap(find.text('Gửi yêu cầu đặt lịch'));
        expect(calls, ['upload', 'booking', 'booking']);
        expect(bodies.last['patientImageId'], bodies.first['patientImageId']);
        expect(
          bodies.last['symptomSummaryResultId'],
          bodies.first['symptomSummaryResultId'],
        );
      }
      expect(bodies.last.containsKey('symptomSummary'), isFalse);
      if (attach) {
        expect(bodies.last['symptomSummaryResultId'], 42);
        expect(bodies.last['symptomSummarySourceVersion'], 'a' * 64);
      } else {
        expect(bodies.single.containsKey('symptomSummaryResultId'), isFalse);
      }
      expect(t.takeException(), isNull);
      await close(t);
    });
  }

  testWidgets('dermatology actions fit a narrow screen with large text', (
    t,
  ) async {
    await setup(bookingReady: true, summaryMode: 'MOCK');
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(2)),
          child: child!,
        ),
        home: const AIChatScreen(dermatology: true),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Chọn ảnh da'), findsOneWidget);
    expect(find.text('Thử AI trên ảnh mẫu'), findsOneWidget);
    final booking = find.text('Chọn giờ khám');
    await t.ensureVisible(booking);
    await t.pumpAndSettle();
    await t.tap(booking);
    await t.pumpAndSettle();
    await t.tap(find.text('Tiếp tục đặt lịch'));
    await t.pumpAndSettle();
    expect(find.byType(BookingForm), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets(
    'blocked real capability, persistent text, no fake result/booking/PDF',
    (t) async {
      await setup();
      await t.pumpWidget(const MaterialApp(home: AIChatScreen()));
      await t.pumpAndSettle();
      expect(find.textContaining('Model chưa sẵn sàng'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Mô tả tổng hợp có dấu');
      await t.tap(find.byTooltip('Gửi mô tả'));
      await t.pumpAndSettle();
      expect(find.text('Mô tả tổng hợp có dấu'), findsOneWidget);
      expect(find.textContaining('Chưa thể đánh giá'), findsOneWidget);
      expect(find.text('Đặt lịch kèm kết quả AI'), findsNothing);
      expect(find.text('Xem báo cáo AI PDF'), findsNothing);
      expect(keys, hasLength(1));
      await t.tap(find.byTooltip('Hội thoại mới'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Lịch sử'));
      await t.pumpAndSettle();
      await t.tap(find.text('Triệu chứng').last);
      await t.pumpAndSettle();
      expect(find.text('Mô tả tổng hợp có dấu'), findsOneWidget);
      await close(t);
    },
  );
  testWidgets(
    'network retry retains key and text, only one successful message',
    (t) async {
      await setup();
      await t.pumpWidget(const MaterialApp(home: AIChatScreen()));
      await t.pumpAndSettle();
      failSend = true;
      await t.enterText(find.byType(TextField), 'DEMO retry');
      await t.tap(find.byTooltip('Gửi mô tả'));
      await t.pumpAndSettle();
      expect(find.text('Thử lại'), findsOneWidget);
      failSend = false;
      await t.tap(find.text('Thử lại'));
      await t.pumpAndSettle();
      expect(keys, hasLength(2));
      expect(keys[0], keys[1]);
      expect(find.text('DEMO retry'), findsOneWidget);
      await close(t);
    },
  );
  testWidgets('late account response is discarded and input/history cleared', (
    t,
  ) async {
    await setup();
    lateRead = Completer<http.Response>();
    await t.pumpWidget(const MaterialApp(home: AIChatScreen()));
    await t.pump();
    await t.pump();
    await auth.logout();
    await t.pump();
    lateRead!.complete(
      jsonResponse({
        'id': 1,
        'messages': [
          {
            'text': 'OLD ACCOUNT CONTENT',
            'createdAt': '2026-10-27T01:00:00Z',
            'status': 'BLOCKED',
          },
        ],
      }),
    );
    await t.pumpAndSettle();
    expect(find.text('OLD ACCOUNT CONTENT'), findsNothing);
    expect(find.textContaining('Phiên đã thay đổi'), findsOneWidget);
    await close(t);
  });
  testWidgets(
    '360 logical width, large text and keyboard, image controls accessible',
    (t) async {
      await setup();
      t.view.physicalSize = const Size(720, 1280);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: const TextScaler.linear(1.6)),
            child: w!,
          ),
          home: const AIChatScreen(),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Ảnh da liễu'));
      await t.pumpAndSettle();
      expect(find.text('Chụp ảnh'), findsOneWidget);
      expect(find.text('Chọn / đổi ảnh'), findsOneWidget);
      await t.tap(find.byType(TextField));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.byTooltip('Gửi mô tả'), findsOneWidget);
      await close(t);
    },
  );
  testWidgets(
    'booking displays authorized report read-only without submitting',
    (t) async {
      await setup();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookingForm(
              aiAssessmentId: 4,
              chatDraft: BookingChatDraft()
                ..choice = BookingChoice(
                  71,
                  'Bác sĩ thử',
                  DateTime(2030, 1, 1),
                  '08:00',
                ),
              onSaved: () async {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Tiếp tục'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byType(AiReportCard));
      await t.pumpAndSettle();
      expect(find.textContaining('Báo cáo AI #4'), findsOneWidget);
      expect(find.textContaining('UNIT ADAPTER ONLY'), findsOneWidget);
      expect(keys, isEmpty);
      await close(t);
    },
  );
  testWidgets(
    'booking image preview is local until the Patient explicitly confirms',
    (t) async {
      final calls = <String>[];
      await setup(bookingReady: true, bookingCalls: calls);
      final picker = TestPicker()
        ..next = XFile.fromData(pixel, name: 'synthetic.png');
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookingForm(
              preferredDoctorId: 71,
              picker: picker,
              onSaved: () async {},
            ),
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await t.ensureVisible(finder);
        await t.pumpAndSettle();
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('booking-selector')));
      final now = clinicNow();
      final day = DateTime(now.year, now.month, now.day + 1);
      await tap(find.text('${day.day}/${day.month}'));
      final slot = find.byKey(const ValueKey('slot-71-08:00'));
      await t.scrollUntilVisible(
        slot,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(slot);
      await tap(find.text('Dùng lựa chọn này'));
      await tap(find.text('Tiếp tục'));
      await tap(find.text('Chọn ảnh'));
      expect(find.byType(Image), findsOneWidget);
      expect(calls, isEmpty);
      await tap(find.text('Xem lại lịch'));
      expect(find.text('1 ảnh riêng tư gửi bác sĩ'), findsOneWidget);
      expect(calls, isEmpty);
      await tap(find.textContaining('Quay lại'));
      expect(find.byType(Image), findsOneWidget);
      await tap(find.text('Xem lại lịch'));
      await tap(find.text('Gửi yêu cầu đặt lịch'));
      expect(calls, ['upload', 'booking']);
      expect(find.byType(Image), findsNothing);
      await close(t);
    },
  );
  testWidgets(
    'private image preview, cancel selection and camera entry use picker adapter only',
    (t) async {
      await setup();
      final picker = TestPicker();
      await t.pumpWidget(MaterialApp(home: AIChatScreen(picker: picker)));
      await t.pumpAndSettle();
      await t.tap(find.text('Ảnh da liễu'));
      await t.pumpAndSettle();
      await t.tap(find.text('Chọn / đổi ảnh'));
      await t.pumpAndSettle();
      expect(find.text('Hủy ảnh'), findsNothing);
      picker.next = XFile.fromData(pixel, name: 'synthetic.png');
      await t.tap(find.text('Chọn / đổi ảnh'));
      await t.pumpAndSettle();
      expect(find.text('Hủy ảnh'), findsOneWidget);
      await t.tap(find.text('Hủy ảnh'));
      await t.pumpAndSettle();
      expect(find.text('Hủy ảnh'), findsNothing);
      await t.tap(find.text('Chụp ảnh'));
      await t.pumpAndSettle();
      expect(picker.sources.last, ImageSource.camera);
      expect(find.text('Hủy ảnh'), findsOneWidget);
      expect(keys, isEmpty);
      await close(t);
    },
  );
  testWidgets(
    'logout removes history sheet content and protected custom PDF late bytes',
    (t) async {
      await setup();
      await t.pumpWidget(const MaterialApp(home: AIChatScreen()));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Lịch sử'));
      await t.pumpAndSettle();
      expect(find.text('Lịch sử hội thoại'), findsOneWidget);
      await auth.logout();
      await t.pumpAndSettle();
      expect(find.text('Lịch sử hội thoại'), findsNothing);
      await close(t);
      await setup();
      final pending = Completer<Uint8List>();
      await t.pumpWidget(
        MaterialApp(
          home: AppointmentPdfScreen(
            appointmentId: 4,
            title: 'Báo cáo AI PDF',
            protectedLoad: true,
            load: (_) => pending.future,
            render: (_) => const Text('PRIVATE PDF'),
          ),
        ),
      );
      await t.pump();
      await auth.logout();
      pending.complete(Uint8List.fromList([1, 2, 3]));
      await t.pumpAndSettle();
      expect(find.text('PRIVATE PDF'), findsNothing);
      expect(find.textContaining('Phiên đã thay đổi'), findsOneWidget);
      await close(t);
    },
  );
  testWidgets(
    'AI ID and draft survive missing-profile gate without booking write',
    (t) async {
      await setup();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookingForm(
              aiAssessmentId: 4,
              chatDraft: BookingChatDraft()
                ..choice = BookingChoice(
                  71,
                  'Bác sĩ thử',
                  DateTime(2030, 1, 1),
                  '08:00',
                ),
              onSaved: () async {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Tiếp tục'));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'Ghi chú thêm (tùy chọn)'),
        'DEMO draft giữ lại',
      );
      await t.tap(find.text('Xem lại lịch'));
      await t.pumpAndSettle();
      await t.tap(find.text('Gửi yêu cầu đặt lịch'));
      await t.pumpAndSettle();
      expect(find.text('Cần bổ sung hồ sơ'), findsOneWidget);
      await t.tap(find.text('Quay lại'));
      await t.pumpAndSettle();
      expect(find.text('DEMO draft giữ lại'), findsOneWidget);
      expect(find.textContaining('Báo cáo AI #4'), findsOneWidget);
      expect(keys, isEmpty);
      await close(t);
    },
  );
  for (final keyboard in [false, true])
    testWidgets(
      'render LDPlayer image composer large text keyboard=$keyboard',
      (t) async {
        await setup();
        t.view.physicalSize = const Size(720, 1280);
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetViewInsets);
        final font = FontLoader('AiRender')
          ..addFont(
            Future.value(
              ByteData.sublistView(
                File('../backend/fonts/Roboto-regular.ttf').readAsBytesSync(),
              ),
            ),
          );
        await font.load();
        final key = GlobalKey();
        final picker = TestPicker()
          ..next = XFile.fromData(pixel, name: 'synthetic.png');
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData(
                useMaterial3: true,
                colorSchemeSeed: Colors.teal,
                fontFamily: 'AiRender',
              ),
              builder: (c, w) => MediaQuery(
                data: MediaQuery.of(c).copyWith(
                  textScaler: const TextScaler.linear(1.6),
                  padding: const EdgeInsets.only(top: 24, bottom: 24),
                ),
                child: w!,
              ),
              home: Scaffold(
                body: AIChatScreen(picker: picker),
                bottomNavigationBar: const SizedBox(
                  height: 56,
                  child: Center(child: Text('Thanh điều hướng Patient')),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('Ảnh da liễu'));
        await t.pumpAndSettle();
        await t.tap(find.text('Chọn / đổi ảnh'));
        await t.pumpAndSettle();
        if (keyboard) {
          t.view.viewInsets = const FakeViewPadding(bottom: 560);
          await t.pumpAndSettle();
        }
        expect(t.takeException(), isNull);
        expect(find.byTooltip('Gửi mô tả').hitTestable(), findsOneWidget);
        await t.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory(
            'build/renders',
          );
          await dir.create(recursive: true);
          await File(
            '${dir.path}/ai-composer-keyboard-$keyboard.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
        await close(t);
      },
    );
}
