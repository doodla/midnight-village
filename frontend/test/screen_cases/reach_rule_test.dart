import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sheet_scaffold.dart';
import 'package:midnight_village/design_system/primitives/until_touched.dart';

import '../helpers/pump_skinned.dart';
import '../helpers/screen_sweep.dart';

// The sweep's reach rule (test/helpers/reach.dart) sees what a finger hits,
// wherever it lies: each plant here is a hole the screen reader's own check
// let through.

Widget _page(Widget body) => Column(
  mainAxisAlignment: MainAxisAlignment.end,
  children: [
    body,
    PrimaryButton(label: Words.forTest('Go'), onPressed: () {}),
  ],
);

Widget _tap(double side, {String? label = 'Small'}) => Semantics(
  button: true,
  label: label,
  onTap: () {},
  excludeSemantics: true,
  child: GestureDetector(
    onTap: () {},
    child: ColoredBox(
      color: Colors.white,
      child: SizedBox.square(dimension: side),
    ),
  ),
);

class _Poke extends TapGestureRecognizer {}

Future<String> _swept(WidgetTester tester, Widget body) async {
  final problems = await sweepScreen(
    tester,
    (t) => pumpSkinned(t, _page(body)),
    const SweepPlan(),
  );
  return problems.join('\n');
}

void main() {
  testWidgets('a tap under 48 is reported at every phone, the main button '
      'aside', (tester) async {
    final said = await _swept(tester, _tap(40));
    expect(
      said,
      contains(
        '"Small" (Column in IconTheme in DefaultTextStyle) takes a '
        'finger at 40x40',
      ),
    );
    expect(said, contains('360x640 text x1.6'));
    expect(said, isNot(contains('"Go"')));
  });

  testWidgets('a tap no screen reader can say or press is reported', (
    tester,
  ) async {
    final unsaid = await _swept(
      tester,
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: const SizedBox.square(dimension: 48),
      ),
    );
    expect(unsaid, contains('a screen reader cannot say'));
    final unpressed = await _swept(
      tester,
      Semantics(
        label: 'Card',
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {},
          child: const SizedBox.square(dimension: 48),
        ),
      ),
    );
    expect(unpressed, contains('a screen reader cannot press'));
  });

  testWidgets('a tap hidden on another part\'s node cannot be pressed', (
    tester,
  ) async {
    final said = await _swept(
      tester,
      SizedBox(
        width: 120,
        height: 160,
        child: Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                label: 'Card',
                onTap: () {},
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {},
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: GestureDetector(
                excludeFromSemantics: true,
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: const SizedBox.square(dimension: 48),
              ),
            ),
          ],
        ),
      ),
    );
    expect(said, contains('a screen reader cannot press'));
    expect(said, isNot(contains('"Card"')));
  });

  testWidgets('a tap hidden from the screen reader is measured', (
    tester,
  ) async {
    final said = await _swept(
      tester,
      GestureDetector(
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: const SizedBox.square(dimension: 40),
      ),
    );
    expect(said, contains('takes a finger at 40x40'));
  });

  testWidgets('padding that takes no hit does not count', (tester) async {
    final outside = await _swept(
      tester,
      Semantics(
        button: true,
        label: 'Padded',
        onTap: () {},
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: GestureDetector(
            excludeFromSemantics: true,
            onTap: () {},
            child: const ColoredBox(
              color: Colors.white,
              child: SizedBox.square(dimension: 36),
            ),
          ),
        ),
      ),
    );
    expect(outside, contains('takes a finger at 36x36'));
    final inside = await _swept(
      tester,
      Semantics(
        button: true,
        label: 'Padded',
        onTap: () {},
        child: GestureDetector(
          onTap: () {},
          child: const Padding(
            padding: EdgeInsets.all(6),
            child: ColoredBox(
              color: Colors.white,
              child: SizedBox.square(dimension: 36),
            ),
          ),
        ),
      ),
    );
    expect(inside, contains('takes a finger at 36x36'));
  });

  testWidgets('a tap at the screen\'s edge, first in a scroll view or past '
      'its fold is measured', (tester) async {
    final edge = await _swept(
      tester,
      Align(alignment: Alignment.centerLeft, child: _tap(40)),
    );
    expect(edge, contains('takes a finger at 40x40'));
    final first = await _swept(
      tester,
      SizedBox(
        height: 120,
        child: SingleChildScrollView(
          child: Column(children: [_tap(40), const SizedBox(height: 400)]),
        ),
      ),
    );
    expect(first, contains('takes a finger at 40x40'));
    final fold = await _swept(
      tester,
      SizedBox(
        height: 120,
        child: SingleChildScrollView(
          child: Column(children: [const SizedBox(height: 2000), _tap(40)]),
        ),
      ),
    );
    expect(fold, contains('takes a finger at 40x40'));
  });

  testWidgets('the last tap in a sheet is measured', (tester) async {
    final opener = GlobalKey();
    final problems = await sweepScreen(tester, (t) async {
      await pumpSkinned(t, _page(SizedBox(key: opener)));
      showModalBottomSheet<void>(
        context: opener.currentContext!,
        isScrollControlled: true,
        builder: (_) => SheetScaffold(
          child: Column(
            children: [
              const SizedBox(height: 900),
              _tap(44, label: 'Last'),
            ],
          ),
        ),
      );
    }, SweepPlan.noMainAction('a sheet is up'));
    final said = problems.join('\n');
    expect(said, contains('"Last" ('));
    expect(said, contains('takes a finger at 44x44'));
  });

  testWidgets('a tap cut by a clip round it takes what shows', (tester) async {
    final said = await _swept(
      tester,
      SizedBox.square(
        dimension: 30,
        child: ClipRect(
          child: OverflowBox(
            minWidth: 48,
            maxWidth: 48,
            minHeight: 48,
            maxHeight: 48,
            child: _tap(48),
          ),
        ),
      ),
    );
    expect(said, contains('"Small" ('));
    expect(said, contains('takes a finger at 30x30'));
  });

  testWidgets('a tap covered by a part that takes the pointer takes what '
      'is left', (tester) async {
    final said = await _swept(
      tester,
      SizedBox.square(
        dimension: 48,
        child: Stack(
          children: [
            _tap(48),
            const Positioned(
              left: 0,
              top: 0,
              right: 0,
              height: 32,
              child: AbsorbPointer(child: ColoredBox(color: Colors.black)),
            ),
          ],
        ),
      ),
    );
    expect(said, contains('takes a finger at 48x16'));
  });

  testWidgets('a tap is found by what its recognizer does, not its name', (
    tester,
  ) async {
    final said = await _swept(
      tester,
      Semantics(
        button: true,
        label: 'Poke',
        onTap: () {},
        excludeSemantics: true,
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            _Poke: GestureRecognizerFactoryWithHandlers<_Poke>(
              _Poke.new,
              (r) => r.onTap = () {},
            ),
          },
          child: const SizedBox.square(dimension: 30),
        ),
      ),
    );
    expect(said, contains('"Poke" ('));
    expect(said, contains('takes a finger at 30x30'));
  });

  testWidgets('a layer the first touch puts away is looked under', (
    tester,
  ) async {
    final said = await _swept(
      tester,
      SizedBox.square(
        dimension: 96,
        child: Stack(
          children: [
            Center(child: _tap(48)),
            Positioned.fill(
              child: UntilTouched(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {},
                ),
              ),
            ),
          ],
        ),
      ),
    );
    expect(said, isNot(contains('"Small"')));
  });
}
