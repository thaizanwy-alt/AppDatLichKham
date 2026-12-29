import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/debug/ime_diagnostics_screen.dart';

void main() {
  testWidgets('IME comparison isolates autocorrect and keeps data local', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: ImeDiagnosticsScreen()));
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(3));
    final previous = tester.widget<TextField>(fields.at(1));
    final candidate = tester.widget<TextField>(fields.at(2));
    expect(previous.autocorrect, true);
    expect(candidate.autocorrect, false);
    expect(candidate.enableSuggestions, previous.enableSuggestions);
    expect(candidate.keyboardType, previous.keyboardType);
    expect(candidate.textCapitalization, previous.textCapitalization);
    expect(candidate.maxLengthEnforcement, previous.maxLengthEnforcement);
    expect(candidate.maxLength, previous.maxLength);

    for (var i = 0; i < 3; i++) {
      await tester.showKeyboard(fields.at(i));
      const value = TextEditingValue(
        text: 'Tiếng Việt tổng hợp',
        selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 0, end: 6),
      );
      tester.testTextInput.updateEditingValue(value);
      await tester.pump();
      expect(tester.widget<TextField>(fields.at(i)).controller!.value, value);
    }
    final metadata = tester
        .widget<Text>(find.byKey(const ValueKey('ime-metadata')))
        .data!;
    expect(metadata, contains('composing=0:6'));
    expect(metadata, isNot(contains('Tiếng')));

    // Leaving and reopening the route discards diagnostic content.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const MaterialApp(home: ImeDiagnosticsScreen()));
    expect(tester.widget<TextField>(fields.first).controller!.text, isEmpty);
  });

  testWidgets('IME fields survive parent and keyboard inset rebuilds', (
    tester,
  ) async {
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(const MaterialApp(home: ImeDiagnosticsScreen()));
    final candidate = find.byType(TextField).at(2);
    await tester.showKeyboard(candidate);
    final before = tester.widget<TextField>(candidate);
    const value = TextEditingValue(
      text: 'Địa chỉ tiếng Việt',
      selection: TextSelection.collapsed(offset: 5),
      composing: TextRange(start: 4, end: 7),
    );
    tester.testTextInput.updateEditingValue(value);
    await tester.pump();
    tester.testTextInput.log.clear();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    tester.element(find.byType(ImeDiagnosticsScreen)).markNeedsBuild();
    await tester.pump();
    final after = tester.widget<TextField>(candidate);
    expect(identical(before.controller, after.controller), true);
    expect(identical(before.focusNode, after.focusNode), true);
    expect(after.focusNode!.hasFocus, true);
    expect(after.controller!.value, value);
    expect(
      tester.testTextInput.log.where(
        (m) => [
          'TextInput.setClient',
          'TextInput.clearClient',
          'TextInput.hide',
        ].contains(m.method),
      ),
      isEmpty,
    );
  });
}
