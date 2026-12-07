import 'dart:math' as math;
import 'dart:ui';

import 'end_board_cards.dart';
import 'end_board_metrics.dart';

// What a card wears for its player at the table (docs/specs/frontend/
// end-board.md, section 2, "The mark" and "Gone"): the place of its word
// tag and how crooked it hangs once its player has left. Both are planned
// for every card, so a mark set or a player leaving never moves anything.
// Pure arithmetic on rectangles.

/// The word tag on a card at [rect]: at its left, on the portrait's foot just
/// above the role's strip, as tall as its word where the portrait has the
/// room, else as tall as the room (its paper's margin given up first, the
/// word set smaller after), and no wider than the card; left of the seal
/// where the seal hangs that low, over the card's left edge if it must.
Rect wordOn(
  Rect rect, {
  required double header,
  required double portraitWidth,
  required double strip,
  required Size word,
  Rect? seal,
}) {
  final top = rect.top + header + EndMetrics.wordIn;
  final bottom =
      rect.top +
      header +
      EndMetrics.portraitHeight(portraitWidth) -
      strip -
      EndMetrics.wordIn;
  final h = math.max(0.0, math.min(word.height, bottom - top));
  final k = math.min(
    1.0,
    (h - EndMetrics.wordPadLeast) / (word.height - EndMetrics.wordPad),
  );
  final w = math.min(
    rect.width - 2 * EndMetrics.wordIn,
    EndMetrics.wordApron +
        (word.width - EndMetrics.wordApron) * math.max(0.0, k),
  );
  var left = rect.left + EndMetrics.wordIn;
  if (seal != null && seal.bottom > bottom - h) {
    left = math.min(left, seal.left - EndMetrics.wordIn - w);
  }
  return Rect.fromLTWH(left, bottom - h, w, h);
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
/// view under the eave and above the foot's lip, moved as little as it can
/// (its top first where the card is taller than the window): a mark set at
/// the foot is seen on the card at once.
double youInView(EndBoardPlan plan, double scroll) {
  final you = plan.cards.where((c) => c.you).firstOrNull;
  if (!plan.scrolls || you == null) return scroll;
  final r = you.reach;
  final top = r.top - EndMetrics.roof;
  final bottom = r.bottom - plan.viewHeight + EndMetrics.lip;
  final most = math.max(0.0, plan.boardHeight - plan.viewHeight);
  return math.min(top, math.max(bottom, scroll)).clamp(0.0, most);
}
