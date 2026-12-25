import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';
import 'package:midnight_village/features/lobby/domain/role_config.dart';
import 'package:midnight_village/features/lobby/presentation/deck_screen.dart';

import '../../helpers/finger.dart';
import '../../helpers/table_setup.dart';
import 'deck_harness.dart';

/// 03 on the painted board: what it holds, and what a finger does.
void main() {
  Finder card(RoleId role) => find.text(role.displayName).hitTestable();

  const screens = [
    Size(411, 915),
    Size(390, 844),
    Size(360, 640),
    Size(360, 560),
    Size(320, 568),
  ];

  testWidgets('every name on it stands whole, in every state and size', (
    tester,
  ) async {
    for (final size in screens) {
      for (final (state, page) in deckStates) {
        await page().pump(tester, size: size);
        for (final text in find.byType(RichText).evaluate()) {
          final box = text.renderObject! as RenderParagraph;
          expect(
            box.didExceedMaxLines ||
                box.getMaxIntrinsicWidth(double.infinity) >
                        box.size.width + 1 &&
                    box.maxLines == 1,
            isFalse,
            reason: '$state at $size: "${box.text.toPlainText()}" is cut',
          );
        }
      }
    }
  });

  testWidgets('a tap puts a card in, and past the last copy all go out', (
    tester,
  ) async {
    final table = DeckHarness(v2Lobby('detail_auto_deck_5'));
    await table.pump(tester);
    final had = table.lobby.tableCards;
    Future<Map<RoleId, int>> after(RoleId role) async {
      table.asked.clear();
      await pressLikeAFinger(tester, card(role));
      await tester.pump();
      return {
        for (final other in RoleId.values)
          if (RegExp(
                '${other.displayName}: (\\d)',
              ).firstMatch(table.asked.single)
              case final m?)
            other: int.parse(m[1]!),
      };
    }

    // Two at a time, one more, and out.
    expect(await after(RoleId.mason), {...had, RoleId.mason: 2});
    expect(await after(RoleId.villager), {
      ...had,
      RoleId.villager: had[RoleId.villager]! + 1,
    });
    expect(had[RoleId.werewolf], RoleConfig.maxCount(RoleId.werewolf));
    expect(await after(RoleId.werewolf), {...had}..remove(RoleId.werewolf));
  });

  testWidgets('a hold reads the card and changes nothing', (tester) async {
    final table = DeckHarness(v2Lobby('detail_auto_deck_5'));
    await table.pump(tester);
    await tester.longPress(card(RoleId.seer));
    await tester.pump(const Duration(seconds: 1));
    expect(table.asked, isEmpty);
    expect(find.text(RoleSheetCopy.close).hitTestable(), findsOneWidget);
  });

  testWidgets('with a card missing the first tap points, the second leaves', (
    tester,
  ) async {
    final table = DeckHarness(v2Lobby('detail_custom_deck_short'));
    await table.pump(tester);
    final fix = find.text(deckFixWords(table.lobby.deckOff!)).hitTestable();
    await pressLikeAFinger(tester, fix);
    await tester.pump(const Duration(milliseconds: 300));
    expect(table.asked, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await pressLikeAFinger(tester, fix);
    await tester.pump();
    expect(table.asked, ['done']);
  });

  testWidgets('pointing brings the roles back from the times', (tester) async {
    final table = DeckHarness(v2Lobby('detail_custom_deck_short'), times: true);
    await table.pump(tester);
    expect(card(RoleId.seer), findsNothing);
    await pressLikeAFinger(
      tester,
      find.text(deckFixWords(table.lobby.deckOff!)).hitTestable(),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(card(RoleId.seer), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the sets, the two sides and the times answer', (tester) async {
    final table = DeckHarness(v2Lobby('detail_auto_deck_5'));
    await table.pump(tester);
    await pressLikeAFinger(tester, find.text(DeckCopy.chips[2]));
    await tester.pump();
    expect(table.asked, ['chip chaos']);
    table.asked.clear();
    await pressLikeAFinger(tester, find.text(DeckCopy.times));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(DeckCopy.hostAway), findsOneWidget);
    await pressLikeAFinger(
      tester,
      find.bySemanticsLabel(SpokenCopy.higher).first,
    );
    await tester.pump();
    expect(table.asked.single, startsWith('talk '));
  });

  testWidgets('what a finger moves is a finger wide', (tester) async {
    for (final size in screens) {
      await DeckHarness(v2Lobby('detail_auto_deck_5')).pump(tester, size: size);
      for (final word in [...DeckCopy.chips, DeckCopy.roles, DeckCopy.times]) {
        final at = tester.getSemantics(find.bySemanticsLabel(word)).rect;
        expect(
          at.height,
          greaterThanOrEqualTo(Sizes.touch),
          reason: '$word $size',
        );
        expect(
          at.width,
          greaterThanOrEqualTo(Sizes.touch),
          reason: '$word $size',
        );
      }
    }
  });
}
