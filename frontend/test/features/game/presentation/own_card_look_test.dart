import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/shell_setup.dart';

/// Every sleeper is asked once to look at their own card, the same whatever
/// the role: a Werewolf, a Mason and a Minion find their partners there (24
/// December 2026: "Nothing to do" was all they read, and almost no Werewolf
/// knew the other before the morning). It covers again by itself.

const _sleepers = {
  'werewolf_pack': 'Ida',
  'mason': 'Fin',
  'minion': 'Cleo',
  'insomniac': null,
  'villager': null,
};

Finder get _face => find.byType(HeldFace);
Finder get _look => find.widgetWithText(PrimaryButton, NightCopy.whoIsWithYou);
Finder get _nothing => find.text(NightCopy.nothingToDo).hitTestable();

Future<ShellSetup> _board(WidgetTester tester, String role) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_$role'),
    learned: Cue.values.toSet(),
  );
  await s.settle(tester);
  return s;
}

Future<void> _tapLook(WidgetTester tester) async {
  await pressLikeAFinger(tester, _look);
  await tester.pump();
  await tester.pump();
}

void main() {
  for (final MapEntry(key: role, value: partner) in _sleepers.entries) {
    testWidgets('$role: asked to look; the look shows, covers by itself and '
        'asks no more', (tester) async {
      final s = await _board(tester, role);
      expect(_look, findsOneWidget);
      expect(_nothing, findsNothing);
      expect(_face, findsNothing);
      await _tapLook(tester);
      expect(_face, findsOneWidget);
      if (partner != null) {
        expect(
          find.descendant(of: _face, matching: find.text(partner)),
          findsOneWidget,
        );
      }
      final size = tester.getSize(_face);
      expect(
        size.height,
        moreOrLessEquals(size.width * NightBoard.sheet, epsilon: 0.5),
        reason: 'one height, whoever looks',
      );
      expect(_look, findsNothing);
      expect(_nothing, findsNothing, reason: 'the foot waits');
      await tester.pump(const Duration(seconds: 2));
      expect(_face, findsOneWidget);
      await tester.pump(const Duration(seconds: 9));
      await tester.pump();
      expect(_face, findsNothing);
      await tester.pump();
      expect(_nothing, findsOneWidget);
      // The card itself does the same, as often as they like.
      await pressLikeAFinger(tester, find.byType(OwnNightCard));
      await tester.pump();
      await tester.pump();
      expect(_face, findsOneWidget);
      await pressAtLikeAFinger(tester, const Offset(10, 300));
      await tester.pump();
      expect(_face, findsNothing, reason: 'a tap anywhere');
      await s.close(tester);
    });
  }

  testWidgets('a finger resting on the open card keeps it', (tester) async {
    final s = await _board(tester, 'werewolf_pack');
    await _tapLook(tester);
    final finger = await tester.startGesture(tester.getCenter(_face));
    await tester.pump(const Duration(seconds: 12));
    expect(_face, findsOneWidget);
    await finger.up();
    await tester.pump();
    expect(_face, findsNothing);
    await s.close(tester);
  });

  testWidgets('a hold is a look too', (tester) async {
    final s = await _board(tester, 'mason');
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(OwnNightCard)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(_face, findsOneWidget);
    await finger.up();
    await tester.pump();
    await tester.pump();
    expect(_face, findsNothing);
    expect(_look, findsNothing);
    await s.close(tester);
  });

  testWidgets('somebody with a choice is not asked', (tester) async {
    final s = await _board(tester, 'seer');
    expect(_look, findsNothing);
    await s.close(tester);
  });
}
