import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/skin_field.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

import '../../helpers/lib_scan.dart';
import '../../helpers/pump_skinned.dart';

// A focused text field's caret stays on. Flutter blinks it twice a second, and
// on the web every frame draws the whole screen, so a screen at rest with a
// focused field drew one every 500 ms for as long as it was open (measured:
// 6 frames in every 3 s on 01, 126 to 167 ms of processor each at 4x
// slow-down). A resting screen with the focus asks for no frame at all.

const _rest = Duration(seconds: 3);
const _step = Duration(milliseconds: 100);

RenderEditable _editable(WidgetTester tester) =>
    tester.state<EditableTextState>(find.byType(EditableText)).renderEditable;

Future<void> _wait(WidgetTester tester, Duration by) =>
    tester.binding.delayed(by);

void _asksForNothing(WidgetTester tester, String when) {
  expect(tester.binding.hasScheduledFrame, isFalse, reason: when);
  expect(SchedulerBinding.instance.transientCallbackCount, 0, reason: when);
}

void _caretDrawn(WidgetTester tester, String when) {
  final editable = _editable(tester);
  expect(editable.showCursor.value, isTrue, reason: when);
  expect(editable.cursorColor!.a, 1.0, reason: '$when: opaque');
  expect(editable.cursorWidth, SkinId.fallback.skin.shape.caret);
  expect(
    tester
        .state<EditableTextState>(find.byType(EditableText))
        .cursorCurrentlyVisible,
    isTrue,
    reason: when,
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget field, {
  bool reduceMotion = false,
}) async {
  await pumpSkinned(
    tester,
    MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: SizedBox(width: 300, child: field),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  final fields = {
    'paper': () =>
        SkinField.paper(autofocus: true, controller: TextEditingController()),
    'code': () =>
        SkinField.code(autofocus: true, controller: TextEditingController()),
  };

  for (final MapEntry(key: kind, value: make) in fields.entries) {
    testWidgets(
      'a focused $kind field rests: no frame, no ticker, the caret drawn the '
      'whole time',
      (tester) async {
        await _pump(tester, make());
        expect(
          tester
              .state<EditableTextState>(find.byType(EditableText))
              .widget
              .focusNode
              .hasFocus,
          isTrue,
        );
        for (var t = Duration.zero; t < _rest; t += _step) {
          await _wait(tester, _step);
          _asksForNothing(tester, 'at ${t.inMilliseconds} ms');
          _caretDrawn(tester, 'at ${t.inMilliseconds} ms');
        }
      },
      variant: TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      }),
    );
  }

  testWidgets('reduced motion changes nothing: the caret is steady and '
      'drawn, no frame is asked for', (tester) async {
    await _pump(tester, fields['paper']!(), reduceMotion: true);
    for (var t = Duration.zero; t < _rest; t += _step) {
      await _wait(tester, _step);
      _asksForNothing(tester, 'at ${t.inMilliseconds} ms');
      _caretDrawn(tester, 'at ${t.inMilliseconds} ms');
    }
  });

  testWidgets('typing a character draws, then the field rests again', (
    tester,
  ) async {
    await _pump(tester, fields['paper']!());
    _asksForNothing(tester, 'before typing');
    await tester.enterText(find.byType(EditableText), 'A');
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'typing draws');
    await tester.pump();
    expect(find.text('A'), findsOneWidget);
    for (var t = Duration.zero; t < _rest; t += _step) {
      await _wait(tester, _step);
      _asksForNothing(tester, 'after typing, at ${t.inMilliseconds} ms');
      _caretDrawn(tester, 'after typing, at ${t.inMilliseconds} ms');
    }
  });

  testWidgets('moving the caret draws it where it went, then rests', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'Ana');
    await _pump(
      tester,
      SkinField.paper(autofocus: true, controller: controller),
    );
    controller.selection = const TextSelection.collapsed(offset: 1);
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'a move draws');
    await tester.pump();
    expect(controller.selection.baseOffset, 1);
    await _wait(tester, _rest);
    _asksForNothing(tester, 'after the move');
    _caretDrawn(tester, 'after the move');
  });

  testWidgets('a field without the focus draws no caret and asks for nothing', (
    tester,
  ) async {
    await _pump(tester, SkinField.paper(controller: TextEditingController()));
    await _wait(tester, _rest);
    _asksForNothing(tester, 'unfocused');
    expect(_editable(tester).hasFocus, isFalse);
  });

  test('the caret is a skin value, thicker than Flutter\'s 2', () {
    for (final id in SkinId.values) {
      expect(id.skin.shape.caret, greaterThan(2), reason: id.label);
    }
  });

  group('every text field of the app is a SkinField', () {
    final fields = RegExp(
      r'\b(TextField|TextFormField|EditableText|CupertinoTextField|'
      r'CupertinoSearchTextField|SelectableText|SearchBar|SearchAnchor|'
      r'Autocomplete|RawAutocomplete|DropdownMenu|DropdownButtonFormField)'
      r'(\.\w+)?\(',
    );

    test('lib/ builds none outside skin_field.dart', () {
      final found = <String>[];
      for (final file in libFiles(
        generated: false,
        allowed: const {
          'lib/design_system/primitives/skin_field.dart':
              'the one place a text field is built',
          'lib/design_system/perf/control_kind.dart':
              'names the kind of a field in a pattern; builds none',
        },
      )) {
        for (final (i, line) in file.codeLines.indexed) {
          if (fields.hasMatch(line)) found.add('${file.path}:${i + 1}: $line');
        }
      }
      expect(
        found,
        isEmpty,
        reason:
            'a text field built outside SkinField blinks its caret, and on the '
            'web each blink draws the whole screen. Build it with SkinField '
            '(skin_field.dart), where the caret is steady.',
      );
    });

    test('the scan sees the one place that builds one', () {
      final built = [
        for (final file in libFiles(generated: false))
          if (file.path == 'lib/design_system/primitives/skin_field.dart')
            file.codeLines.where(fields.hasMatch).length,
      ];
      expect(built, [1]);
    });
  });
}
