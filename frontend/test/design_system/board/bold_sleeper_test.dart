import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_card.dart';
import 'package:midnight_village/design_system/board/board_foot.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_places.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';

import '../../helpers/finger.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

/// The painted night on the phone of a player it asks nothing of.
void main() {
  const size = Size(320, 568);

  Future<BoldHarness> up(WidgetTester tester, String sample) async {
    final board = BoldHarness(recordedMe(sample), hour: BoardHour.night);
    await board.pump(tester, size: size);
    return board;
  }

  /// Under the open card nothing is said: it may say something to do.
  Future<void> underTheCard(WidgetTester tester) async {
    bool said() => tester
        .widget<Visibility>(
          find
              .descendant(
                of: find.byType(BoardFoot),
                matching: find.byType(Visibility),
              )
              .first,
        )
        .visible;
    expect(said(), isTrue);
    final hold = await tester.startGesture(
      tester.getCenter(find.byKey(BoldNight.ownKey)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(said(), isFalse);
    await hold.up();
    await tester.pumpAndSettle();
    expect(said(), isTrue);
  }

  testWidgets('before the night asks: an hourglass on the ground, read out, '
      'which bobs the own card', (tester) async {
    final handle = tester.ensureSemantics();
    await up(tester, 'me_choose_prompt_window1_sleeper');
    expect(find.text(NightCopy.nightFalls), findsOneWidget);
    expect(find.bySemanticsLabel(NightCopy.nothingToDo), findsNothing);
    final wait = find.bySemanticsLabel(SpokenCopy.wait);
    expect(wait, findsOneWidget);
    final at = tester.getRect(find.byType(WaitingMark));
    final foot = size.height - BoardPlaces(size: size, friends: 6).foot;
    expect(at.top, greaterThanOrEqualTo(foot), reason: 'on the ground');
    expect(at.bottom, lessThanOrEqualTo(size.height));

    final card = find
        .descendant(
          of: find.byType(HandCard),
          matching: find.byType(BoardPiece),
        )
        .first;
    final rest = tester.getTopLeft(card).dy;
    await pressLikeAFinger(tester, wait);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getTopLeft(card).dy, lessThan(rest));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(card).dy, rest);

    await underTheCard(tester);
    expect(wait, findsOneWidget);
    handle.dispose();
  });

  testWidgets('with a teammate told: the button opens the own card, then asks '
      'no more', (tester) async {
    final handle = tester.ensureSemantics();
    final board = await up(tester, 'me_choose_prompt_mason');
    expect(find.text(ChoosePrompt.fromMe(board.me).kind.title), findsOneWidget);
    await pressLikeAFinger(tester, find.text(TalkCopy.myNight));
    await tester.pump(HandCard.way);
    expect(find.byType(OwnFront), findsOneWidget);
    await tester.pump(const Duration(seconds: 60));
    await tester.pumpAndSettle();
    expect(find.byType(OwnFront), findsNothing);
    expect(find.text(TalkCopy.myNight), findsNothing);
    final nothing = find.bySemanticsLabel(NightCopy.nothingToDo);
    expect(nothing, findsOneWidget);
    await underTheCard(tester);
    expect(nothing, findsOneWidget);
    expect(board.sent, isEmpty);
    handle.dispose();
  });
}
