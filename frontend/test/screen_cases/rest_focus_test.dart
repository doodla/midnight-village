import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/still_screen.dart';
import 'sweep_run.dart';

// The rest rule (still_screen.dart) holds a focused text field like every
// other part: its caret is no source of frames. This finds the catalogue's
// states that open with the focus in a field, so the rule is not holding
// nothing: 01 gives its empty name field the focus ("type a name"), and those
// are the states the sweep's "at rest" test watches for a caret that blinks.

bool _focusInField() {
  final focus = FocusManager.instance.primaryFocus?.context;
  if (focus == null) return false;
  return focus.findAncestorWidgetOfExactType<EditableText>() != null ||
      focus.widget is EditableText;
}

void main() {
  final focused = <String>[];
  final states = [
    for (final entry in sweptEntries())
      if (entry.id.startsWith('01-')) entry,
  ];
  for (final entry in states) {
    testWidgets('${entry.id} opened', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(411, 784);
      await entry.build!(tester);
      for (var i = 0; i < (entry.frames ?? 10); i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      if (_focusInField()) focused.add(entry.id);
    });
  }

  test('01 opens with the focus in a field, and the rest rule watches it', () {
    expect(focused, contains('01-join'));
    expect(
      focused.where(restNotYet.containsKey),
      isEmpty,
      reason: 'a state with the focus in a field is not on the rest to-do',
    );
  });

  test('no field is an allowed source of frames for its caret', () {
    expect(restSources.keys, isNot(contains('SkinField')));
    expect(restSources.keys, isNot(contains('EditableText')));
    expect(restSources.keys, isNot(contains('_Editable')));
  });
}
