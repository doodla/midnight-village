import 'dart:math' as math;
import 'dart:ui';

import 'end_board_cards.dart';
import 'end_board_metrics.dart';

// What a card wears for its player at the table (docs/specs/frontend/
// end-board.md, section 2, "The mark" and "Gone"): the place of its stamp
// and how crooked it hangs once its player has left. Both are planned
// for every card, so a mark set or a player leaving never moves anything.
// Pure arithmetic on rectangles.

/// The stamp on card [c]: just under its name, centred, as big as [word]
/// (its word and the stamp round it at this phone's text size) where the
/// card has the room, else set smaller, never under [least] of it (the
/// reading floor), over the card's sides if it must; lower where its ribbon
/// or dealt card hangs over that, left of its seal, as they lie with the card
/// turned.
Rect wordOn(EndCard c, {required Size word, required double least}) {
  final top = c.rect.top + c.header + EndMetrics.wordIn;
  final foot = c.stripUpright.top - EndMetrics.wordIn;
  final fits = math.min(
    (c.rect.width - 2 * EndMetrics.wordIn) / word.width,
    (foot - top) / word.height,
  );
  final k = math.max(math.min(least, 1.0), math.min(1.0, fits));
  var at = Rect.fromLTWH(
    c.rect.center.dx - word.width * k / 2,
    top,
    word.width * k,
    word.height * k,
  );
  final over = [c.ribbonDrawn, c.dealtRect].nonNulls;
  while (at.bottom < foot && over.any((p) => p.overlaps(c.onCard(at)))) {
    at = at.translate(0, 1);
  }
  if (c.sealRect case final seal?) {
    final most = at.left - (seal.left - EndMetrics.wordIn - at.width);
    for (var moved = 0.0; moved < most; moved++) {
      if (!seal.overlaps(c.onCard(at))) break;
      at = at.translate(-1, 0);
    }
  }
  return at;
}

/// [a] with the most crook ([EndMetrics.crookDegrees], the way it leans) at
/// which it covers nothing of [all] but itself, either way the others hang;
/// [a] as it is when none does.
EndCard crookedOf(EndCard a, List<EndCard> all) {
  if (a.noOne) return a;
  final way = a.angle < 0 ? -1.0 : 1.0;
  for (final degrees in EndMetrics.crookDegrees) {
    final bent = a.crooked(way * degrees * math.pi / 180);
    if (_clear(bent, all)) return bent;
  }
  return a;
}

bool _clear(EndCard a, List<EndCard> all) {
  final box = a.crookedLeaned;
  final word = a.wordDrawn;
  // Its own tag clear of what is pinned on it; its own strand clear of it.
  for (final part in [a.sealRect, a.dealtRect, a.ribbonDrawn]) {
    if (part != null && word != null && part.overlaps(word)) return false;
  }
  if (a.tags.any((t) => t.rect.overlaps(box))) return false;
  for (final b in all) {
    if (b.id == a.id) continue;
    final theirs = [
      b.lies.deflate(1),
      b.dealtRect,
      b.ribbonDrawn,
      b.sealRect,
      b.pin,
      b.wordDrawn,
      ...b.tags.map((t) => t.rect),
    ].nonNulls;
    if (theirs.any((r) => r.overlaps(box))) return false;
  }
  return true;
}

/// Where the board stands, from [scroll], with the viewer's own card whole in
/// view, clear of the eave and of the foot's lip, moved as little as it can
/// (its top first where the card is taller than the window): a mark set at
/// the foot is seen on the card at once.
double youInView(EndBoardPlan plan, double scroll) {
  final you = plan.cards.where((c) => c.you).firstOrNull;
  if (!plan.scrolls || you == null) return scroll;
  final r = you.reach;
  // Clear of both, as far as the window has the room.
  final air =
      ((plan.viewHeight - EndMetrics.roof - EndMetrics.lip - r.height) / 2)
          .clamp(0.0, EndMetrics.clear);
  final top = r.top - EndMetrics.roof - air;
  final bottom = r.bottom - plan.viewHeight + EndMetrics.lip + air;
  final most = math.max(0.0, plan.boardHeight - plan.viewHeight);
  return math.min(top, math.max(bottom, scroll)).clamp(0.0, most);
}
