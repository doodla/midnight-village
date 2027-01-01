import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../helpers/finger.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'board_harness.dart';

/// A card looked at while the Doppelganger looks covers itself in the next
/// window: a tap still meant for it picks nobody.
void main() {
  for (final role in ['seer', 'robber']) {
    testWidgets('$role: a late tap picks nobody, the next one does', (
      tester,
    ) async {
      final board = BoardHarness(
        recordedMe('me_choose_prompt_window1_sleeper'),
        learned: Cue.values.toSet(),
      );
      await board.pump(tester);
      await pressLikeAFinger(tester, find.byType(OwnNightCard));
      await tester.pump();
      await tester.pump();
      board.show(recordedMe('me_choose_prompt_$role'));
      await tester.pumpWidget(board.build());
      expect(find.byType(HeldFace), findsOneWidget);
      for (var i = 0; i < 2000 && tester.any(find.byType(HeldFace)); i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(find.byType(HeldFace), findsNothing);
      final cards = find.byType(FaceDownCard);
      int picked() => tester
          .widgetList<FaceDownCard>(cards)
          .where((card) => card.selected)
          .length;
      await tester.pump(const Duration(milliseconds: 80));
      await pressAtLikeAFinger(tester, tester.getCenter(cards.at(2)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(picked(), 0);
      await tester.pump(const Duration(milliseconds: 400));
      await pressAtLikeAFinger(tester, tester.getCenter(cards.at(2)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(picked(), 1);
      await tester.pump(const Duration(seconds: 20));
    });
  }
}
