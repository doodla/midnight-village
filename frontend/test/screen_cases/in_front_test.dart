// What the sweep's rules leave out as under this phone's open settings
// (`inFront`) is really out of reach (`underSettingsProblems`): a flag set
// with the screen not closed off is red, for a finger and for a screen reader.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/foot_row.dart';

import '../helpers/in_front.dart';

const _screen = Size(800, 600);

Future<void> _pump(
  WidgetTester tester, {
  bool taken = true,
  bool finger = true,
  bool reader = true,
}) => tester.pumpWidget(
  Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      fit: StackFit.expand,
      children: [
        FootTaken(
          taken: taken,
          child: Center(
            child: GestureDetector(
              onTap: () {},
              child: const SizedBox.square(
                dimension: 100,
                child: Text('Under'),
              ),
            ),
          ),
        ),
        BlockSemantics(
          blocking: reader,
          child: IgnorePointer(
            ignoring: !finger,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: () {},
              child: const Align(
                alignment: Alignment.topLeft,
                child: Text('Over'),
              ),
            ),
          ),
        ),
      ],
    ),
  ),
);

void main() {
  testWidgets('closed off from both, it is well', (tester) async {
    await _pump(tester);
    expect(underSettingsProblems(tester, _screen), isEmpty);
    expect(inFront(tester.element(find.text('Under'))), isFalse);
    expect(inFront(tester.element(find.text('Over'))), isTrue);
  });

  testWidgets('a finger that still gets through is told', (tester) async {
    await _pump(tester, finger: false);
    expect(underSettingsProblems(tester, _screen), [
      contains('a finger still reaches'),
    ]);
  });

  testWidgets('a screen reader that is still given it is told', (tester) async {
    await _pump(tester, reader: false);
    expect(underSettingsProblems(tester, _screen), [
      contains('a screen reader is still given "Under"'),
    ]);
  });

  testWidgets('with no settings open the screen is in front, and nothing is '
      'asked', (tester) async {
    await _pump(tester, taken: false, finger: false, reader: false);
    expect(underSettingsProblems(tester, _screen), isEmpty);
    expect(inFront(tester.element(find.text('Under'))), isTrue);
  });
}
