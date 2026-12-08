import 'dart:math' as math;
import 'dart:ui';

import 'end_board.dart';
import 'end_board_metrics.dart';

// Where the Hunter's slip hangs (docs/specs/frontend/end-board.md, section 2),
// once every card is placed: it costs the board no
// height. Pure arithmetic on rectangles.

/// What a slip may never lie on, on [c]: its name, its role's strip, its
/// stamp, its seal, ribbon and pin, and its tags.
List<Rect> slipMustClear(EndCard c) => [
  c.nameText,
  if (!c.noOne) c.stripRect,
  ?c.wordDrawn,
  ?c.sealRect,
  ?c.ribbonDrawn,
  ?c.pin,
  ...c.tags.map((t) => t.rect),
];

/// The Hunter's slip: hung between [from] and [to] under the twine, where
/// it covers no card's name, role, stamp, tag, seal, ribbon or pin, and no
/// card but those two. Nearest the middle between them first, never further
/// than [slipAtTwine] lets it; where nothing there is clear, it hangs between
/// them (a plan `coversNothing` then refuses).
Rect placeSlip({
  required EndCard from,
  required EndCard to,
  required List<EndCard> all,
  required double boardWidth,
  required double boardHeight,
  required double width,
}) {
  final w = width + EndMetrics.slipRoom;
  const h = EndMetrics.slipHeight;
  final a = from.rect, b = to.rect;
  Offset centre;
  if (from.row == to.row) {
    final left = a.left < b.left ? a : b;
    final right = a.left < b.left ? b : a;
    centre = Offset(
      (left.right + right.left) / 2,
      math.min(a.top, b.top) + from.rect.height * 0.62,
    );
  } else {
    centre = Offset(
      (a.center.dx + b.center.dx) / 2,
      (a.center.dy + b.center.dy) / 2,
    );
  }
  bool clean(Rect s) {
    for (final c in all) {
      if (slipMustClear(c).any((r) => s.overlaps(r.inflate(2)))) return false;
      // No card but the two it hangs between.
      if (c.id != from.id && c.id != to.id && s.overlaps(c.lies)) {
        return false;
      }
    }
    return true;
  }

  // How much of the cards' faces it covers: least wins, then the nearest to
  // the middle between the two (it hangs between them, not on one).
  double covered(Rect s) {
    var area = 0.0;
    for (final c in all) {
      final over = s.intersect(c.lies);
      if (over.width > 0 && over.height > 0) area += over.width * over.height;
    }
    return area;
  }

  final reach = twineOf(from, to);
  final tries = <Offset>[
    for (var y = reach.top; y <= reach.bottom; y += 4)
      for (var x = reach.left; x <= reach.right; x += 8) Offset(x, y) - centre,
  ]..sort((p, q) => p.distanceSquared.compareTo(q.distanceSquared));
  Rect? best;
  var least = double.infinity;
  for (final t in tries) {
    final s = Rect.fromCenter(center: centre + t, width: w, height: h);
    if (s.left < EndMetrics.insetX ||
        s.right > boardWidth - EndMetrics.insetX ||
        s.top < 0 ||
        s.bottom > boardHeight - EndMetrics.lip) {
      continue;
    }
    if (!clean(s)) continue;
    final area = covered(s);
    if (area < least - 1) {
      least = area;
      best = s;
      if (area == 0) break;
    }
  }
  return best ?? Rect.fromCenter(center: centre, width: w, height: h);
}

/// Where the middle of a slip between [from] and [to] may be: over the two
/// cards and what lies between them, and [EndMetrics.slipReach] round them,
/// so it is read as on their twine.
Rect twineOf(EndCard from, EndCard to) =>
    from.rect.expandToInclude(to.rect).inflate(EndMetrics.slipReach);

/// Whether the slip [s] hangs at the twine between [from] and [to].
bool slipAtTwine(Rect s, EndCard from, EndCard to) =>
    twineOf(from, to).inflate(0.5).contains(s.center);

/// The hard rule (spec 1 and 2), on a whole board: no card lies on another,
/// either way it hangs; what hangs on a card (its dealt card, ribbon, seal,
/// stamp, pin and tags) covers no other card and no other card's tag; a
/// tag, seal, stamp or ribbon not its own card's name, and its stamp
/// not its own role's strip, seal, ribbon or dealt card; the Hunter's slip
/// covers no name, role, stamp, tag, seal or ribbon and no card but the two
/// it hangs between, at their twine. A step of `EndFit` that breaks it is not taken.
bool coversNothing(EndBoardPlan plan) {
  final cards = plan.cards;
  for (final a in cards) {
    final word = a.wordDrawn;
    final hung = [
      a.dealtRect,
      a.ribbonRect,
      a.sealRect,
      a.pin,
      word,
      ...a.tags.map((t) => t.rect),
    ].nonNulls;
    for (final t in [a.ribbonRect, a.sealRect, ...a.tags.map((t) => t.rect)]) {
      if (t != null && t.overlaps(a.nameText)) return false;
    }
    if (word != null) {
      // The name and the strip turn with the card, the tag on it too:
      // upright, as they lie on the card.
      final upright = a.wordRect!;
      if (upright.overlaps(a.stripUpright)) return false;
      if (upright.overlaps(a.nameText)) return false;
      for (final part in [a.sealRect, a.ribbonDrawn, a.dealtRect]) {
        if (part != null && part.overlaps(word)) return false;
      }
    }
    for (final b in cards) {
      if (a.id == b.id) continue;
      if (a.lies.overlaps(b.lies.deflate(1))) return false;
      if (hung.any((h) => h.overlaps(b.lies))) return false;
      for (final t in a.tags) {
        if (b.tags.any((u) => t.rect.overlaps(u.rect))) return false;
      }
    }
  }
  for (final pick in plan.picks) {
    final s = pick.slip;
    if (!slipOnBoard(s, plan)) return false;
    final from = cards.firstWhere((c) => c.id == pick.hunterId);
    final to = cards.firstWhere((c) => c.id == pick.pickId);
    if (!slipAtTwine(s, from, to)) return false;
    for (final c in cards) {
      if (slipMustClear(c).any(s.overlaps)) return false;
      if (c.id != pick.hunterId && c.id != pick.pickId && s.overlaps(c.lies)) {
        return false;
      }
    }
  }
  return true;
}

/// Whether the Hunter's slip [s] hangs on the board's paper: inside its
/// sides, below its top and above the foot's lip, where nothing clips it.
bool slipOnBoard(Rect s, EndBoardPlan plan) =>
    s.left >= 0 &&
    s.right <= plan.boardWidth &&
    s.top >= 0 &&
    s.bottom <= plan.boardHeight - EndMetrics.lip;
