import 'dart:math' as math;
import 'dart:ui';

import '../../domain/end_board_cards.dart';
import '../../domain/end_board_metrics.dart';

// Where the trial's slip lies on the end board, pure: in what is seen of the
// board, near the seer's card, over no name, vote or lamp.

/// The slip lies askew, its edge torn: this much air round what it clears.
const _air = 5.0;

/// The page's place of the board's own (0, 0), scrolled by [scroll].
Offset _origin(EndBoardPlan plan, double scroll) =>
    Offset(EndMetrics.boardMargin / 2, plan.boardTop - scroll);

/// What is seen of the board, in the page.
Rect _seen(EndBoardPlan plan) => Rect.fromLTRB(
  EndMetrics.boardMargin,
  plan.boardTop,
  plan.screen.width - EndMetrics.boardMargin,
  plan.boardTop + plan.viewHeight - EndMetrics.lip,
);

/// The middle of [id]'s card in the page, kept in what is seen.
Offset cardInPage(EndBoardPlan plan, double scroll, int id) {
  final at = plan.card(id).rect.center + _origin(plan, scroll);
  final seen = _seen(plan);
  return Offset(
    at.dx.clamp(seen.left, seen.right),
    at.dy.clamp(seen.top, math.max(seen.top, seen.bottom)),
  );
}

/// What the slip never covers, in the page: names, votes, the Hunter's slip
/// and the lamp.
List<Rect> keptClear(EndBoardPlan plan, double scroll) => [
  for (final r in [
    for (final c in plan.cards) ...[
      c.onCard(c.nameRect),
      for (final tag in c.tags) tag.rect,
    ],
    for (final pick in plan.picks) pick.slip,
    plan.lantern,
  ])
    r.shift(_origin(plan, scroll)).inflate(_air),
];

bool coversKept(Rect slip, EndBoardPlan plan, double scroll) =>
    keptClear(plan, scroll).any(slip.overlaps);

double _shared(Rect a, Rect b) {
  final r = a.intersect(b);
  return r.width <= 0 || r.height <= 0 ? 0 : r.width * r.height;
}

/// The middle of a slip of [size] that covers least, the seer's card
/// ([seer]) near.
Offset slipPlace(EndBoardPlan plan, double scroll, Size size, int seer) {
  final seen = _seen(plan);
  final from = cardInPage(plan, scroll, seer);
  final o = _origin(plan, scroll);
  final kept = keptClear(plan, scroll);
  final roles = [
    for (final c in plan.cards) c.stripRect.shift(o).inflate(_air),
  ];
  final faces = [for (final c in plan.cards) c.portrait.shift(o)];
  var best = seen.center;
  var least = double.infinity;
  final right = math.max(seen.left, seen.right - size.width);
  final bottom = math.max(seen.top, seen.bottom - size.height);
  for (var y = seen.top; y <= bottom; y += 4) {
    for (var x = seen.left; x <= right; x += 4) {
      final slip = Offset(x, y) & size;
      final cost =
          kept.fold(0.0, (sum, r) => sum + _shared(slip, r)) * 1000 +
          roles.fold(0.0, (sum, r) => sum + _shared(slip, r)) * 5 +
          faces.fold(0.0, (sum, r) => sum + _shared(slip, r)) * 0.05 +
          (slip.center - from).distance;
      if (cost < least) {
        least = cost;
        best = slip.center;
      }
    }
  }
  return best;
}
