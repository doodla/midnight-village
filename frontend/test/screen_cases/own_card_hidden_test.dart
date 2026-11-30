// Every night board state of the catalogue (test_screens/screen_catalogue.dart,
// the states whose id is screen 06's) that draws the player's own card is held
// to the own card rule (test/helpers/same_for_every_role.dart): at rest it names
// and draws no role, held it shows the board's face, let go it hides it. At
// the owner's phone's size.
import 'package:flutter_test/flutter_test.dart';

import '../../test_screens/screen_catalogue.dart';
import '../helpers/same_for_every_role.dart';
import '../helpers/screen_sweep.dart';

void main() {
  final boards = [
    for (final entry in screenCatalogue)
      if (entry.build != null && entry.id.startsWith('06-')) entry,
  ];

  test('the catalogue has night boards to hold', () {
    expect(boards, isNotEmpty);
  });

  for (final entry in boards) {
    testWidgets('${entry.id}: the own card is face down at rest, held it '
        'shows the face, let go it hides it', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = sweepSizes[3];
      addTearDown(tester.view.reset);
      if (entry.textScale != 1) {
        tester.platformDispatcher.textScaleFactorTestValue = entry.textScale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      await entry.build!(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        ownCard,
        findsOneWidget,
        reason: '${entry.id} is a night board: it draws the own card',
      );
      expect(await ownCardProblems(tester), isEmpty, reason: entry.id);
    });
  }
}
