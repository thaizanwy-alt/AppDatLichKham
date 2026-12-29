import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/models/booking_availability.dart' show bookingDate;
import 'package:frontend/models/booking_time.dart';
import 'package:frontend/views/doctor/clinic_shift_screen.dart';

final _now = clinicNow();
final _monday = _now.add(Duration(days: 8 - _now.weekday));
final rosterStart = bookingDate(_monday);
final _legacyDay = bookingDate(_monday.add(const Duration(days: 1)));
final _closedDay = bookingDate(_monday.add(const Duration(days: 5)));

Map<String, dynamic> roster() => {
  'days': [rosterStart, _legacyDay, _closedDay],
  'roster': [
    {'date': rosterStart, 'count': 1},
  ],
  'assignments': [
    {
      'id': 91,
      'date': rosterStart,
      'type': 'morning',
      'start': '08:00',
      'end': '12:00',
      'clinicManaged': true,
      'status': 'ACTIVE',
    },
    {
      'id': 90,
      'date': _legacyDay,
      'type': 'morning',
      'start': '07:00',
      'end': '11:00',
      'clinicManaged': false,
      'status': 'ACTIVE',
    },
  ],
};
void main() {
  testWidgets(
    'renders week, warning, legacy read-only and all-day split choice on narrow large text',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      String? saved;
      var data = roster();
      await t.pumpWidget(
        MaterialApp(
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: const TextScaler.linear(1.6)),
            child: w!,
          ),
          home: ClinicShiftScreen(
            load: () async => data,
            save: (day, period) async {
              saved = '$day/$period';
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Chưa đủ 2 bác sĩ trong ngày.'), findsWidgets);
      expect(find.textContaining('08:00–12:00'), findsWidgets);
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(
        find.text('Đổi buổi làm'),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('shift-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Đổi buổi làm'));
      await t.pumpAndSettle();
      await t.tap(find.text('Đổi buổi làm'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('shift-period-all')), findsOneWidget);
      await t.ensureVisible(find.byKey(const ValueKey('shift-period-all')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('shift-period-all')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('save-shift')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('save-shift')));
      await t.pumpAndSettle();
      expect(saved, '$rosterStart/all');
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'load error has retry; cancel dialog does not change ca without confirmation',
    (t) async {
      var calls = 0, cancelled = 0;
      await t.pumpWidget(
        MaterialApp(
          home: ClinicShiftScreen(
            load: () async {
              if (calls++ == 0) throw Exception('network');
              return roster();
            },
            cancel: (id) async {
              cancelled++;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Thử lại'), findsOneWidget);
      await t.tap(find.text('Thử lại'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Hủy ca'),
        100,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('shift-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.tap(find.text('Hủy ca'));
      await t.pumpAndSettle();
      await t.tap(find.text('Giữ ca'));
      await t.pumpAndSettle();
      expect(cancelled, 0);
    },
  );
}
