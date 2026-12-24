import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/primitives/swap_arrows.dart';
import 'package:midnight_village/features/game/domain/end_board.dart';
import 'package:midnight_village/features/game/domain/own_line.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_own_line.dart';
import 'package:midnight_village/features/game/presentation/end/end_reveal.dart';

// The one line over the foot (`EndOwnLine`), found and measured as it is drawn.

EndBoardPlan drawnPlan(WidgetTester tester) =>
    tester.widget<EndBoardWindow>(find.byType(EndBoardWindow)).plan;

Finder get ownLineBox {
  final line = find.byType(EndOwnLine);
  final height = (line.evaluate().first.widget as EndOwnLine).line.height;
  return find.descendant(
    of: line,
    matching: find.byWidgetPredicate(
      (w) => w is SizedBox && w.height == height,
    ),
  );
}

OwnLine drawnLine(WidgetTester tester) =>
    tester.widget<EndOwnLine>(find.byType(EndOwnLine)).line;

/// How much of the line is seen now.
double ownLineSeen(WidgetTester tester) => tester
    .renderObjectList<RenderRevealPaint>(
      find.descendant(
        of: find.byType(EndOwnLine),
        matching: find.byType(RevealPaint),
      ),
    )
    .fold(1, (seen, r) => seen * r.seen);

Finder inOwnLine(Finder what) =>
    find.descendant(of: find.byType(EndOwnLine), matching: what);

/// "now" is said of you, never of another player: after one swap it stands in
/// one phrase with "You", every name before the arrows and your card alone
/// after it; after more, it is at least twice as far from the card before it
/// as from the one after.
void expectNowIsYours(WidgetTester tester, String why) {
  final line = drawnLine(tester);
  final cards = inOwnLine(find.byType(BoardCard));
  final held = tester.getRect(cards.last);
  if (line.kind == OwnLineKind.folded) {
    final now = tester.getRect(inOwnLine(find.text(EndCopy.now)));
    final after = held.left - now.right;
    expect(after, greaterThan(0), reason: why);
    expect(
      now.left - tester.getRect(cards.first).right,
      greaterThanOrEqualTo(2 * after),
      reason: why,
    );
    return;
  }
  const said = EndCopy.youNow;
  final you = tester.getRect(inOwnLine(find.text(said)));
  final arrows = tester.getRect(
    inOwnLine(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is SwapArrows,
      ),
    ).first,
  );
  final onCard = find.descendant(of: cards, matching: find.byType(Text));
  final others = inOwnLine(find.byType(Text)).evaluate().toSet()
    ..removeAll(onCard.evaluate())
    ..removeAll(inOwnLine(find.text(said)).evaluate());
  expect(others, isNotEmpty, reason: why);
  for (final other in others) {
    final box = other.renderObject! as RenderBox;
    expect(
      box.localToGlobal(box.size.topRight(Offset.zero)).dx,
      lessThan(arrows.left),
      reason: '$why: $other',
    );
  }
  expect(arrows.right, lessThan(you.left), reason: why);
  expect(held.left, greaterThan(you.right), reason: why);
  expect(held.left - you.right, lessThan(6), reason: why);
}

void onPhone(WidgetTester tester, Size size) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
}
