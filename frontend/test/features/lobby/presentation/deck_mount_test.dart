import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';
import 'package:midnight_village/features/lobby/presentation/deck_screen.dart';

import '../../../../test_screens/table_fixtures.dart';

void main() {
  for (final (width, scale, columns) in [(390.0, 1.0, 3), (320.0, 1.6, 2)]) {
    testWidgets('the $columns-column role grid shares the page scroller', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpDeckGrid(tester);

      final page = find.byType(DeckView);
      final cards = find.descendant(of: page, matching: find.byType(RoleCard));
      final scroller = find.descendant(
        of: page,
        matching: find.byType(Scrollable),
      );
      expect(scroller, findsOneWidget);
      expect(tester.widgetList<RoleCard>(cards).map((w) => w.role), deckOrder);
      final first = tester.getRect(cards.first);
      expect(
        first.width / first.height,
        closeTo(RoleCard.gridCellAspect, .001),
      );
      for (final (i, role) in deckOrder.indexed) {
        final box = tester.getRect(cards.at(i));
        final expected = first.shift(
          Offset(
            (i % columns) * (first.width + Space.md),
            (i ~/ columns) * (first.height + Space.mdPlus),
          ),
        );
        expect(box, rectMoreOrLessEquals(expected), reason: role.name);
      }
      await tester.ensureVisible(cards.last);
      await tester.pump();
      expect(cards.last.hitTestable(), findsOneWidget);
    });
  }
}
