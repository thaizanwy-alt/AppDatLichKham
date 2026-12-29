import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/widgets/booking_selector.dart';
import 'package:frontend/views/doctor/clinic_shift_screen.dart';
import 'package:frontend/services/api_client.dart';
import 'package:frontend/widgets/schedule_day_strip.dart';
import 'clinic_shift_test.dart' show roster, rosterStart;

Map<String, dynamic> compactAvailability(String date) => {
  'date': date,
  'slotMinutes': 15,
  'periods': [
    {'id': 'morning', 'label': 'Sáng', 'start': '08:00', 'end': '12:00'},
    {'id': 'afternoon', 'label': 'Chiều', 'start': '13:00', 'end': '17:00'},
  ],
  'doctors': [
    for (final id in [1, 2])
      {
        'id': id,
        'active': true,
        'name': id == 1
            ? 'Bác sĩ An · Khám tổng quát'
            : 'Bác sĩ Bình · Khám tổng quát',
        'specialty': 'Khám tổng quát',
        'slots': [
          for (final h in [8, 9, 10, 11, 13, 14, 15, 16])
            for (final m in [0, 15, 30, 45])
              {
                'time':
                    '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}',
                'status': id == 1
                    ? (h < 12 ? 'booked' : 'free')
                    : (h < 12 ? 'free' : 'no_shift'),
              },
        ],
      },
  ],
};
Future<void> tap(WidgetTester t, Finder f) async {
  await reveal(t, f);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> reveal(WidgetTester t, Finder f) async {
  if (f.evaluate().isNotEmpty) return;
  final root = find.byKey(const ValueKey('selector-scroll'));
  final scroll = find
      .descendant(of: root, matching: find.byType(Scrollable))
      .first;
  t.state<ScrollableState>(scroll).position.jumpTo(0);
  await t.pumpAndSettle();
  if (f.evaluate().isEmpty)
    await t.scrollUntilVisible(f, 150, scrollable: scroll);
  await t.pumpAndSettle();
}

bool canConfirm(WidgetTester t) =>
    t
        .widget<FilledButton>(find.byKey(const ValueKey('confirm-slot')))
        .onPressed !=
    null;
Future<void> openSelector(WidgetTester t) async {
  await t.pumpWidget(
    MaterialApp(
      home: BookingSelector(
        load: (date, {excludeAppointmentId}) async => compactAvailability(date),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'one Doctor/period grid, explicit choice, shared mode state and invalidation on Doctor/period changes',
    (t) async {
      await openSelector(t);
      expect(find.byKey(const ValueKey('slot-grid')), findsNothing);
      expect(canConfirm(t), false);
      await tap(t, find.byKey(const ValueKey('doctor-1')));
      expect(
        t
            .widget<ChoiceChip>(find.byKey(const ValueKey('period-afternoon')))
            .selected,
        true,
      );
      expect(find.byKey(const ValueKey('slot-1-08:00')), findsNothing);
      expect(find.byKey(const ValueKey('slot-2-08:00')), findsNothing);
      await tap(t, find.byKey(const ValueKey('slot-1-13:00')));
      expect(canConfirm(t), true);
      await tap(t, find.text('Theo bác sĩ'));
      expect(canConfirm(t), true);
      expect(
        t
            .widget<ChoiceChip>(find.byKey(const ValueKey('slot-1-13:00')))
            .selected,
        true,
      );
      await tap(t, find.byKey(const ValueKey('doctor-2')));
      expect(canConfirm(t), false);
      await reveal(t, find.textContaining('Bác sĩ đã đổi'));
      expect(find.textContaining('Bác sĩ đã đổi'), findsOneWidget);
      await reveal(t, find.byKey(const ValueKey('slot-2-08:00')));
      expect(
        t
            .widget<ChoiceChip>(find.byKey(const ValueKey('slot-2-08:00')))
            .selected,
        false,
      );
      await tap(t, find.byKey(const ValueKey('slot-2-08:00')));
      await tap(t, find.byKey(const ValueKey('period-afternoon')));
      expect(canConfirm(t), false);
      await reveal(t, find.textContaining('Buổi đã đổi'));
      expect(find.textContaining('Buổi đã đổi'), findsOneWidget);
      await reveal(t, find.byKey(const ValueKey('slot-2-13:00')));
      expect(
        t
            .widget<ChoiceChip>(find.byKey(const ValueKey('slot-2-13:00')))
            .onSelected,
        null,
      );
      await tap(t, find.byKey(const ValueKey('period-morning')));
      await tap(t, find.byKey(const ValueKey('slot-2-08:00')));
      await reveal(t, find.byType(ScheduleDayStrip));
      final strip = t.widget<ScheduleDayStrip>(find.byType(ScheduleDayStrip));
      final otherDay = strip.days.firstWhere((day) => day != strip.selected);
      await tap(t, find.byKey(ValueKey('day-$otherDay')));
      expect(canConfirm(t), false);
      await reveal(t, find.textContaining('Ngày đã đổi'));
      expect(find.textContaining('Ngày đã đổi'), findsOneWidget);
    },
  );
  testWidgets(
    'confirmation refresh detects occupied slot without returning a replacement',
    (t) async {
      var calls = 0;
      await t.pumpWidget(
        MaterialApp(
          home: BookingSelector(
            load: (date, {excludeAppointmentId}) async {
              final d = compactAvailability(date);
              if (calls++ > 0) {
                for (final s in d['doctors'][1]['slots']) {
                  s['status'] = 'booked';
                }
              }
              return d;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('doctor-2')));
      await tap(t, find.byKey(const ValueKey('slot-2-08:00')));
      await tap(t, find.byKey(const ValueKey('confirm-slot')));
      expect(calls, 2);
      expect(canConfirm(t), false);
      await reveal(t, find.textContaining('vừa hết chỗ'));
      expect(find.textContaining('vừa hết chỗ'), findsOneWidget);
    },
  );
  testWidgets(
    'full day disables new registration but existing owner can manage; cancel requires confirmation and retains held ca on error',
    (t) async {
      var saves = 0, cancels = 0;
      var value = roster();
      value['roster'] = [
        {'date': rosterStart, 'count': 3},
      ];
      value['assignments'] = [];
      await t.pumpWidget(
        MaterialApp(
          home: ClinicShiftScreen(
            load: () async => value,
            save: (d, p) async {
              saves++;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(find.byKey(const ValueKey('save-shift')))
            .onPressed,
        null,
      );
      expect(
        t
            .widget<ChoiceChip>(find.byKey(const ValueKey('shift-period-all')))
            .onSelected,
        null,
      );
      expect(saves, 0);
      await t.pumpWidget(const SizedBox());
      value = roster();
      value['roster'] = [
        {'date': rosterStart, 'count': 3},
      ];
      await t.pumpWidget(
        MaterialApp(
          home: ClinicShiftScreen(
            load: () async => value,
            cancel: (id) async {
              cancels++;
              throw const ApiFailure(
                ApiFailureKind.validation,
                'Ca còn lịch giữ chỗ.',
                409,
              );
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(find.byKey(const ValueKey('save-shift')))
            .onPressed,
        isNotNull,
      );
      await tap(t, find.byKey(const ValueKey('cancel-91')));
      await tap(t, find.text('Giữ ca'));
      expect(cancels, 0);
      await tap(t, find.byKey(const ValueKey('cancel-91')));
      await tap(t, find.text('Xác nhận hủy'));
      expect(cancels, 1);
      expect(find.byKey(const ValueKey('cancel-91')), findsOneWidget);
      expect(find.text('Ca còn lịch giữ chỗ.'), findsOneWidget);
    },
  );
  for (final spec in [
    (const Size(720, 1280), 2.0, 1.0),
    (const Size(640, 1280), 2.0, 2.0),
    (const Size(1280, 720), 2.0, 1.6),
  ]) {
    testWidgets('layout and fixed confirmation ${spec.$1} scale ${spec.$3}', (
      t,
    ) async {
      t.view.physicalSize = spec.$1;
      t.view.devicePixelRatio = spec.$2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final fonts = File(
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/roboto-regular.ttf',
      );
      if (fonts.existsSync()) {
        await t.runAsync(() async {
          final loader = FontLoader('ScheduleRender');
          loader.addFont(
            fonts.readAsBytes().then((b) => ByteData.sublistView(b)),
          );
          await loader.load();
          final icons = FontLoader('MaterialIcons');
          icons.addFont(
            File(
              '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
            ).readAsBytes().then((b) => ByteData.sublistView(b)),
          );
          await icons.load();
        });
      }
      final boundary = GlobalKey();
      Widget app(Widget child) => RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: Colors.teal,
            fontFamily: fonts.existsSync() ? 'ScheduleRender' : null,
          ),
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(c).copyWith(
              textScaler: TextScaler.linear(spec.$3),
              padding: const EdgeInsets.only(top: 24, bottom: 24),
            ),
            child: w!,
          ),
          home: _PushedScreen(child: child),
        ),
      );
      await t.pumpWidget(
        app(
          BookingSelector(
            load: (date, {excludeAppointmentId}) async =>
                compactAvailability(date),
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('doctor-2')));
      await tap(t, find.byKey(const ValueKey('slot-2-08:00')));
      expect(find.byKey(const ValueKey('slot-grid')), findsOneWidget);
      if (spec.$3 == 1.0) {
        expect(
          t.getTopLeft(find.byKey(const ValueKey('slot-2-08:00'))).dy,
          t.getTopLeft(find.byKey(const ValueKey('slot-2-08:45'))).dy,
        );
        expect(
          t.getTopLeft(find.byKey(const ValueKey('slot-2-09:00'))).dy,
          greaterThan(
            t.getTopLeft(find.byKey(const ValueKey('slot-2-08:00'))).dy,
          ),
        );
      }
      final rect = t.getRect(find.byKey(const ValueKey('confirm-slot')));
      expect(rect.bottom, lessThanOrEqualTo(spec.$1.height / spec.$2 - 24));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(canConfirm(t), true);
      expect(t.takeException(), isNull);
      if (Platform.isWindows) {
        await t.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory(
            'build/renders',
          );
          await dir.create(recursive: true);
          await File(
            '${dir.path}/patient-${(spec.$1.width / spec.$2).round()}x${(spec.$1.height / spec.$2).round()}-${spec.$3}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await t.pumpWidget(const SizedBox());
      final doctorBoundary = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: doctorBoundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              useMaterial3: true,
              colorSchemeSeed: Colors.teal,
              fontFamily: fonts.existsSync() ? 'ScheduleRender' : null,
            ),
            builder: (c, w) => MediaQuery(
              data: MediaQuery.of(c).copyWith(
                textScaler: TextScaler.linear(spec.$3),
                padding: const EdgeInsets.only(top: 24, bottom: 24),
              ),
              child: w!,
            ),
            home: ClinicShiftScreen(load: () async => roster()),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('save-shift')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      if (Platform.isWindows) {
        await t.runAsync(() async {
          final image =
              await (doctorBoundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'build/renders/doctor-${(spec.$1.width / spec.$2).round()}x${(spec.$1.height / spec.$2).round()}-${spec.$3}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    });
  }
}

class _PushedScreen extends StatefulWidget {
  final Widget child;
  const _PushedScreen({required this.child});
  @override
  State<_PushedScreen> createState() => _PushedState();
}

class _PushedState extends State<_PushedScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted)
        Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => widget.child));
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}
