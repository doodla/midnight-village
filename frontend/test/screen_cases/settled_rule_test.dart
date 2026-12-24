import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';

import '../helpers/pump_skinned.dart';
import '../helpers/settled_parts.dart';

/// Two buttons, the upper one held down for its answer or not.
Widget _buttons(ButtonTap tap) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    PrimaryButton(label: DeckCopy.done, tap: tap, onPressed: () {}),
    PrimaryButton(label: CardCopy.ready, onPressed: () {}),
  ],
);

void main() {
  testWidgets('a button that stays down for the server is no part the finger '
      'pressed', (tester) async {
    await pumpSkinned(tester, _buttons(ButtonTap.sending));
    await tester.pumpAndSettle();
    expect(await touchProblems(tester), isEmpty);
  });

  testWidgets('any other part down beside the one touched is reported', (
    tester,
  ) async {
    await pumpSkinned(
      tester,
      Column(
        children: [
          const PressLayer(
            press: AlwaysStoppedAnimation(1),
            child: SizedBox(width: 80, height: 40),
          ),
          _buttons(ButtonTap.rest),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(
      (await touchProblems(tester)).join('\n'),
      contains('presses 2 parts at once'),
    );
  });
}
