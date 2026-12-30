import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:frontend/services/skin_photo.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/views/patient/skin_chat.dart';
import 'auth_test_support.dart';

final pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAACXBIWXMAAAPoAAAD6AG1e1JrAAAAEUlEQVQImWMQXPUfjhiI4wAAv7IboWGKr+QAAAAASUVORK5CYII=',
);

class Picker extends ImagePicker {
  int calls = 0;
  ImageSource? lastSource;
  bool deny = false, cancel = false;
  @override
  Future<LostDataResponse> retrieveLostData() async => LostDataResponse.empty();
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    calls++;
    lastSource = source;
    expect(preferredCameraDevice, CameraDevice.rear);
    expect(requestFullMetadata, isFalse);
    if (deny) throw PlatformException(code: 'camera_access_denied');
    return cancel ? null : XFile.fromData(pixel, name: 'synthetic.png');
  }
}

void main() {
  test('QA56 keeps recent course duration and exact negation separate', () {
    for (final report in [
      {
        'narrative': ['Ngứa ở tay 1 tuần. 2 ngày nay không lan'],
      },
      {
        'narrative': ['Ngứa ở tay 1 tuần', '2 ngày nay không lan'],
      },
    ]) {
      final value = reviewSkinStory({
        ...report,
        'since': '1 tuần',
        'course': '2 ngày nay không lan',
      });
      expect(value.symptoms, 'Ngứa ở tay');
      expect(value.onset, '1 tuần');
      expect(value.progression, '2 ngày nay không lan');
    }
  });
  test(
    'QA55 keeps negative progression when the report is a single sentence',
    () {
      for (final raw in [
        'Ngua o tay 5 ngay khong lan',
        'Ngứa ở tay 5 ngày, không lan',
      ]) {
        final result = reviewSkinStory({
          'course': raw,
          'since': '5 ngày',
          'narrative': [raw],
        });
        expect(result.onset, '5 ngày');
        expect(
          result.progression,
          raw.endsWith('khong lan') ? 'khong lan' : 'không lan',
        );
        expect(result.symptoms, raw.split(' 5 ').first);
      }
      final changed = reviewSkinStory({
        'course': 'Có lan',
        'narrative': ['Đính chính là không ngứa'],
      });
      expect(changed.progression, isNull);
      const raw = 'Ngứa nhưng không thấy lan';
      expect(
        reviewSkinStory({
          'course': raw,
          'narrative': [raw],
        }).progression,
        raw,
      );
    },
  );
  test(
    'portrait EXIF is baked into pixels, private JPEG metadata removed',
    () async {
      // Solid 32x12 JPEG, EXIF orientation 6 and a synthetic description.
      final raw = base64Decode(
        '/9j/4AAQSkZJRgABAQAAAQABAAD/4QBKRXhpZgAATU0AKgAAAAgAAgEOAAIAAAAbAAAAJgESAAMAAAABAAYAAAAAAABTWU5USEVUSUNfUFJJVkFURV9MT0NBVElPTgAA/9sAQwAIBgYHBgUIBwcHCQkICgwUDQwLCwwZEhMPFB0aHx4dGhwcICQuJyAiLCMcHCg3KSwwMTQ0NB8nOT04MjwuMzQy/9sAQwEJCQkMCwwYDQ0YMiEcITIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIy/8AAEQgADAAgAwEiAAIRAQMRAf/EABUAAQEAAAAAAAAAAAAAAAAAAAAH/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/EABYBAQEBAAAAAAAAAAAAAAAAAAAFB//EABQRAQAAAAAAAAAAAAAAAAAAAAD/2gAMAwEAAhEDEQA/AI4A3FMAAf/Z',
      );
      expect(latin1.decode(raw), contains('SYNTHETIC_PRIVATE_LOCATION'));
      final decoded = await privatePixels(raw);
      final header = ByteData.sublistView(decoded);
      expect([header.getUint32(16), header.getUint32(20)], [12, 32]);
      expect(
        latin1.decode(decoded),
        isNot(contains('SYNTHETIC_PRIVATE_LOCATION')),
      );
      expect(latin1.decode(decoded), isNot(contains('eXIf')));
    },
  );
  test('reject impostor and invalid HEIF with JPEG guidance', () async {
    await expectLater(privatePixels(Uint8List(32)), throwsFormatException);
    await expectLater(
      privatePixels(Uint8List.fromList('0000ftypheic0000'.codeUnits)),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'hint',
          contains('JPEG'),
        ),
      ),
    );
    final out = await privatePixels(pixel);
    expect(out.take(8), pixel.take(8));
    expect(latin1.decode(out), isNot(contains('eXIf')));
  });
  late Picker picker;
  int calls = 0;
  Completer<http.Response>? pending;
  Future<void> start(
    WidgetTester t, {
    bool directGalleryOnWeb = false,
  }) async {
    picker = Picker();
    calls = 0;
    final auth = mockAuth(
      handler: (r) async {
        if (r.url.path == '/auth/login') {
          return jsonResponse({
            'accessToken': syntheticToken(
              DateTime.now().add(const Duration(minutes: 15)),
            ),
            'tokenType': 'Bearer',
            'expiresIn': 900,
            'account': accountJson('PATIENT'),
          });
        }
        if (r.url.path == '/auth/me') {
          return jsonResponse({'account': accountJson('PATIENT')});
        }
        if (r.url.path == '/ai/skin-chat/turn') {
          calls++;
          if (pending != null) return pending!.future;
          return jsonResponse({}, 503);
        }
        return jsonResponse({'count': 0});
      },
    );
    await auth.login('DEMO', 'synthetic');
    ApiService.configure(auth);
    t.view.physicalSize = const Size(320, 630);
    t.view.devicePixelRatio = 1;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      t.view.resetViewInsets();
    });
    await t.pumpWidget(
      MaterialApp(
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(
            c,
          ).copyWith(textScaler: const TextScaler.linear(1.35)),
          child: child!,
        ),
        home: SkinChat(
          onBack: () {},
          picker: picker,
          directGalleryOnWeb: directGalleryOnWeb,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> closePreview(WidgetTester t, String label) async {
    await t.runAsync(() async {
      await t.tap(find.text(label));
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 3),
    );
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    ApiService.notificationCount.dispose();
    ApiService.auth.dispose();
  }

  Future<void> capture(WidgetTester t, Finder f) async {
    await t.runAsync(() async {
      await t.tap(f);
      await Future<void>.delayed(const Duration(milliseconds: 260));
    });
    await t.pumpAndSettle();
  }

  testWidgets('QA64 empty send and Back keep an unsent draft private', (
    t,
  ) async {
    await start(t);
    await t.tap(find.byTooltip('Gửi'));
    await t.pumpAndSettle();
    expect(find.textContaining('trước khi gửi'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Ngứa ở cổ tay trái');
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Ngứa ở cổ tay trái'), findsOneWidget);
    if (find.text('Tiếp tục chat').evaluate().isEmpty) {
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
    }
    expect(find.text('Tiếp tục chat'), findsOneWidget);
    await t.tap(find.text('Tiếp tục chat'));
    await t.pumpAndSettle();
    expect(find.text('Ngứa ở cổ tay trái'), findsOneWidget);
    expect(calls, 0);
    await end(t);
  });
  testWidgets('camera double tap, deny, cancel: no network or draft loss', (
    t,
  ) async {
    await start(t);
    final button = find.byTooltip('Chụp ảnh');
    await t.enterText(find.byType(TextField), 'Câu nháp\nkhông sốt');
    picker.cancel = true;
    await t.tap(button);
    await t.tap(button);
    await t.pumpAndSettle();
    expect(picker.calls, 1);
    await t.pump(const Duration(milliseconds: 310));
    picker.deny = true;
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.text('Thư viện'), findsOneWidget);
    expect(find.text('Câu nháp\nkhông sốt'), findsOneWidget);
    expect(calls, 0);
    await end(t);
  });
  testWidgets(
    'retake and cancel preserve old photo, 135% and keyboard, failure does not navigate',
    (t) async {
      await start(t);
      await t.enterText(find.byType(TextField), 'Giữ nguyên');
      final camera = find.byTooltip('Chụp ảnh');
      await capture(t, camera);
      await capture(t, find.text('Chụp lại'));
      expect(picker.calls, 2);
      await closePreview(t, 'Dùng ảnh');
      expect(find.text('Ảnh nháp'), findsOneWidget);
      await capture(t, camera);
      await closePreview(t, 'Hủy');
      expect(find.text('Ảnh nháp'), findsOneWidget);
      expect(calls, 0);
      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      await t.pumpAndSettle();
      expect(
        t.getBottomRight(find.byTooltip('Gửi')).dy,
        lessThanOrEqualTo(350),
      );
      await t.tap(find.byTooltip('Gửi'));
      await t.pumpAndSettle();
      expect(calls, 1);
      expect(find.text('Giữ nguyên'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      expect(find.text('Đặt lịch'), findsOneWidget);
      expect(t.takeException(), isNull);
      await end(t);
    },
  );
  if (const bool.fromEnvironment('MEDAI_CHAT_55')) {
    testWidgets('QA55 editable source and unselected sharing at 135%', (
      t,
    ) async {
      await start(t);
      await capture(t, find.byTooltip('Chụp ảnh'));
      await closePreview(t, 'Dùng ảnh');
      await t.enterText(find.byType(TextField), 'Ngứa ở tay');
      pending = Completer<http.Response>();
      await t.tap(find.byTooltip('Gửi'));
      await t.pump();
      pending!.complete(
        jsonResponse({
          'state': 'ASK_ONE',
          'message': 'Từ khi nào?',
          'app_activation_allowed': false,
          'revision': 1,
          'story': {
            'narrative': ['Ngứa ở tay'],
            'itchStatus': 'có',
          },
        }),
      );
      pending = null;
      await t.pumpAndSettle();
      expect(find.text('Sửa lời kể'), findsOneWidget);
      await t.ensureVisible(find.text('Sửa lời kể'));
      await t.tap(find.text('Sửa lời kể'));
      await t.pumpAndSettle();
      expect(find.text('Cập nhật'), findsOneWidget);
      await t.enterText(find.byType(TextFormField), 'Không ngứa ở tay');
      pending = Completer<http.Response>();
      await t.ensureVisible(find.text('Cập nhật'));
      await t.tap(find.text('Cập nhật'));
      // Resolve before advancing the fake clock through the request timeout.
      pending!.complete(
        jsonResponse({
          'state': 'ASK_ONE',
          'message': 'Từ khi nào?',
          'app_activation_allowed': false,
          'revision': 2,
          'story': {
            'narrative': ['Không ngứa ở tay'],
            'itchStatus': 'phủ định',
          },
        }),
      );
      await t.pumpAndSettle();
      pending = null;
      expect(calls, 2);
      await t.drag(find.byType(ListView).first, const Offset(0, -720));
      await t.pumpAndSettle();
      expect(find.text('Cảm giác ngứa · phủ định'), findsOneWidget);
      await t.tap(find.text('Đặt lịch'));
      await t.pumpAndSettle();
      final boxes = t.widgetList<CheckboxListTile>(
        find.byType(CheckboxListTile),
      );
      expect(boxes.length, 2);
      expect(boxes.every((b) => b.value == false), isTrue);
      expect(find.text('Nhận xét nghiên cứu V3'), findsNothing);
      expect(t.takeException(), isNull);
      await end(t);
    });
  }
  testWidgets('ignore a late reply after logout', (t) async {
    await start(t);
    await t.enterText(find.byType(TextField), 'Nháp phiên cũ');
    pending = Completer<http.Response>();
    await t.tap(find.byTooltip('Gửi'));
    await t.pump();
    await ApiService.auth.logout();
    pending!.complete(
      jsonResponse({
        'message': 'private answer',
        'state': 'PHOTO_REQUIRED',
        'story': {},
      }),
    );
    pending = null;
    await t.pumpWidget(const SizedBox());
    expect(find.text('private answer'), findsNothing);
    expect(t.takeException(), isNull);
    await end(t);
  });
  testWidgets('discard response after photo removal', (t) async {
    await start(t);
    await capture(t, find.byTooltip('Chụp ảnh'));
    await closePreview(t, 'Dùng ảnh');
    pending = Completer<http.Response>();
    await t.tap(find.byTooltip('Gửi'));
    await t.pump();
    await t.tap(find.byTooltip('Gỡ ảnh'));
    await t.pump();
    pending!.complete(
      jsonResponse({
        'message': 'late response',
        'revision': 1,
        'state': 'OFFER',
        'story': {},
      }),
    );
    pending = null;
    await t.pumpAndSettle();
    expect(find.text('late response'), findsNothing);
    expect(find.text('Xem ngay từ ảnh'), findsNothing);
    await end(t);
  });
  testWidgets(
    'directGalleryOnWeb opens gallery picker directly without bottom sheet',
    (t) async {
      await start(t, directGalleryOnWeb: true);
      picker.cancel = true;
      await t.tap(find.byTooltip('Thêm ảnh'));
      await t.pumpAndSettle();
      expect(picker.calls, 1);
      expect(picker.lastSource, ImageSource.gallery);
      expect(find.text('Chụp ảnh'), findsNothing);
      expect(t.takeException(), isNull);
      await end(t);
    },
  );
}
