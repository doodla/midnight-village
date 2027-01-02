import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/primitives/end_lantern.dart';
import 'package:midnight_village/design_system/primitives/sliced_art.dart';
import 'package:midnight_village/design_system/primitives/vote_tag.dart';
import 'package:midnight_village/design_system/primitives/you_seal.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/domain/night_timeline.dart';
import 'package:midnight_village/features/game/presentation/end/end_night.dart';

import 'end_links.dart' show nightNow;

// The rules a middle card lifted onto the board keeps, read off the screen as
// drawn (docs/specs/frontend/end-board.md, section 8): it lies under the one
// who acted, and covers nothing. No
// card is let off because the step is not about it, nor because the step is:
// a card lying on another player's is read as that player's.

/// What a middle card lifted onto the board for the step on screen lies on,
/// one line each: any player's card (its name and role are on it), a seal, a
/// vote tag, the lantern or the board's frame.
List<String> nightLiftFaults(WidgetTester tester) {
  final night = nightNow(tester);
  if (night == null || !night.on) return const [];
  Finder onBoard(Finder what) =>
      find.descendant(of: find.byType(NightBoard), matching: what);
  // The box a card fills, turned as it is drawn.
  Rect? cardOf(CardPlace place) {
    final card = onBoard(find.byKey(night.placeKey(place)));
    if (card.evaluate().isEmpty) return null;
    final faces = find.descendant(of: card, matching: find.byType(BoardCard));
    return EndMetrics.leaned(
      tester.getRect(card),
      tester.widget<BoardCard>(faces.first).angle,
    );
  }

  final things = [
    for (final place in night.placed)
      if (place case PlayerPlace(:final playerId))
        if (cardOf(place) case final rect?) ('player $playerId\'s card', rect),
    for (final e in onBoard(find.byType(YouSeal)).evaluate())
      ('the seal', tester.getRect(find.byWidget(e.widget))),
    for (final e in onBoard(find.byType(EndLantern)).evaluate())
      ('the lantern', tester.getRect(find.byWidget(e.widget))),
    // The day's tags are hidden at night: one that shows counts.
    for (final e in find.byType(VoteTag).hitTestable().evaluate())
      ('a vote tag', tester.getRect(find.byWidget(e.widget))),
  ];
  final board = tester.getRect(find.byType(BoardFrame));
  final inside = (
    board.left + EndMetrics.insetX - 0.5,
    board.right - EndMetrics.insetX + 0.5,
  );
  final middles = [
    for (final place in night.placed)
      if (place is CenterPlace) ?cardOf(place),
  ];
  final actor = switch (night.current?.actors) {
    [final first, ...] => cardOf(PlayerPlace(first)),
    _ => null,
  };
  return [
    if (actor != null && middles.isNotEmpty)
      if (middles.reduce((a, b) => a.expandToInclude(b)) case final all)
        if (all.top < actor.bottom ||
            (all.center.dx - actor.center.dx).abs() > 1 &&
                (all.left - board.left - EndMetrics.insetX).abs() > 1 &&
                (board.right - EndMetrics.insetX - all.right).abs() > 1)
          '${night.line}: $all is not under $actor',
    for (final place in night.placed)
      if (place case CenterPlace(:final index))
        if (cardOf(place) case final lifted?)
          if (lifted.left < inside.$1 || lifted.right > inside.$2)
            '${night.line}: middle card $index $lifted lies on the frame',
    for (final place in night.placed)
      if (place case CenterPlace(:final index))
        if (cardOf(place) case final lifted?)
          for (final (what, rect) in things)
            if (rect.deflate(0.5).overlaps(lifted))
              '${night.line}: middle card $index $lifted lies on $what $rect',
  ];
}
