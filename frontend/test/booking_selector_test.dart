import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/models/booking_availability.dart';
import 'package:frontend/models/booking_time.dart';
import 'package:frontend/widgets/booking_selector.dart';

Map<String, dynamic> availabilityJson(
  String date, {
  String name = 'Doctor A',
  String status = 'free',
}) => {
  'date': date,
  'slotMinutes': 15,
  'periods': [
    {'id': 'morning', 'label': 'Sáng', 'start': '08:00', 'end': '12:00'},
    {'id': 'afternoon', 'label': 'Chiều', 'start': '13:00', 'end': '17:00'},
  ],
  'doctors': [
    {
      'id': 71,
      'name': name,
      'specialty': 'Tổng hợp',
      'slots': [
        {'time': '08:00', 'status': status},
        {'time': '08:15', 'status': 'booked'},
        {'time': '11:45', 'status': 'no_shift'},
        {'time': '13:00', 'status': 'past'},
      ],
    },
  ],
};
void main() {
  testWidgets(
    'changing doctors after picking a time keeps the last card in the horizontal viewport',
    (t) async {
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = const Size(720, 1280);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          home: BookingSelector(
            load: (date, {excludeAppointmentId}) async {
              final data = availabilityJson(date);
              data['doctors'] = [
                for (int i = 1; i <= 7; i++)
                  {
                    ...data['doctors'][0] as Map,
                    'id': i,
                    'name': 'Bác sĩ QA $i',
                  },
              ];
              return data;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      Finder item(String key) => find.byKey(ValueKey(key));
      await t.tap(item('doctor-1'));
      await t.pumpAndSettle();
      await t.ensureVisible(item('slot-1-08:00'));
      await t.pumpAndSettle();
      await t.tap(item('slot-1-08:00'));
      await t.pumpAndSettle();
      expect(t.widget<FilledButton>(item('confirm-slot')).onPressed, isNotNull);
      final card = item('doctor-7');
      await t.ensureVisible(card);
      await t.pumpAndSettle();
      await t.tap(card);
      await t.pumpAndSettle();
      expect(t.getRect(card).left, greaterThanOrEqualTo(0));
      expect(t.getRect(card).right, lessThanOrEqualTo(360));
      expect(item('slot-7-08:00'), findsOneWidget);
      expect(t.widget<FilledButton>(item('confirm-slot')).onPressed, isNull);
      expect(item('slot-1-08:00'), findsNothing);
    },
  );
  test(
    'both modes use one snapshot and ranges contain whole 15-minute slots',
    () {
      final data = BookingAvailability.fromJson(availabilityJson('2027-01-01'));
      expect(data.visibleTime('11:45', 'morning', null, null), true);
      expect(data.visibleTime('13:00', 'morning', null, null), false);
      expect(data.visibleTime('08:00', 'all', '08:00', '08:00'), false);
      expect(data.visibleTime('08:00', 'all', '08:00', '08:15'), true);
      expect(
        data.contains(BookingChoice(71, 'A', DateTime(2027), '08:15')),
        false,
      );
    },
  );
  testWidgets(
    'modes share statuses, busy slots disabled, selection explicit and return complete choice',
    (tester) async {
      var calls = 0;
      BookingChoice? choice;
      Future<Map<String, dynamic>> load(
        String date, {
        int? excludeAppointmentId,
      }) async {
        calls++;
        expect(excludeAppointmentId, 19);
        return availabilityJson(date);
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  choice = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          BookingSelector(load: load, excludeAppointmentId: 19),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('slot-grid')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('doctor-71')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.byKey(const ValueKey('slot-71-08:15')))
            .onSelected,
        isNull,
      );
      await tester.scrollUntilVisible(
        find.text('Dùng lựa chọn này'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Dùng lựa chọn này'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Theo bác sĩ'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('slot-grid')), findsOneWidget);
      expect(calls, 1);
      await tester.ensureVisible(find.byKey(const ValueKey('slot-71-08:00')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('slot-71-08:00')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Dùng lựa chọn này'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dùng lựa chọn này'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(choice?.doctorId, 71);
      expect(choice?.time, '08:00');
      expect(choice?.label, contains('08:00–08:15'));
    },
  );
  testWidgets('stale day response cannot replace the current results', (
    tester,
  ) async {
    final old = Completer<Map<String, dynamic>>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: BookingSelector(
          load: (date, {excludeAppointmentId}) async {
            calls++;
            return calls == 1
                ? old.future
                : availabilityJson(date, name: 'Current Doctor');
          },
        ),
      ),
    );
    await tester.pump();
    final today = clinicNow();
    await tester.tap(find.text('${today.day}/${today.month}'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    old.complete(availabilityJson('2020-01-01', name: 'Stale Doctor'));
    await tester.pumpAndSettle();
    expect(find.text('Current Doctor'), findsOneWidget);
    expect(find.text('Stale Doctor'), findsNothing);
  });
  testWidgets(
    'invalid previous selection asks reselect, never selects another doctor; narrow large text wraps',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = clinicNow();
      await tester.pumpWidget(
        MaterialApp(
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: w!,
          ),
          home: BookingSelector(
            initial: BookingChoice(
              9,
              'Old',
              DateTime(now.year, now.month, now.day + 1),
              '08:00',
            ),
            load: (date, {excludeAppointmentId}) async =>
                availabilityJson(date),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.textContaining('Lựa chọn trước không còn hợp lệ'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.textContaining('Lựa chọn trước không còn hợp lệ'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Dùng lựa chọn này'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Dùng lựa chọn này'),
            )
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
