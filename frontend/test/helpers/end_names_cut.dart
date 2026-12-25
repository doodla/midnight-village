import 'dart:ui';

import 'package:midnight_village/features/game/domain/end_board.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';

// "No edge cuts through a name" and its one exception
// (docs/specs/frontend/end-board.md, section 3, rule 9), as checks on a plan.

/// The names an edge of the window cuts as [plan] opens, or, with [at], were
/// it scrolled there.
List<String> namesCut(EndBoardPlan plan, {double? at}) {
  final top = at ?? plan.initialScroll;
  final foot = top + plan.viewHeight - EndMetrics.lip;
  bool across(Rect name, double edge) =>
      name.top < edge - 0.02 && name.bottom > edge + 0.02;
  return [
    for (final c in plan.cards)
      if (across(c.nameSet, top) || across(c.nameSet, foot)) c.name,
  ];
}

/// The one opening that may cut a name: nobody hanged, the board at its top,
/// and every scroll that cuts none hides a player's name or a whole vote the
/// top shows.
bool cleanCostsOne(EndBoardPlan plan) {
  if (plan.cards.any((c) => c.hanged) || plan.initialScroll != 0) return false;
  final seen = plan.viewHeight - EndMetrics.lip;
  final most = plan.boardHeight - plan.viewHeight;
  final kept = [
    for (final c in plan.cards) ...[
      if (!c.noOne) c.nameSet,
      for (final t in c.tags) t.rect,
    ],
  ].where((r) => r.top >= 0 && r.bottom <= seen).toList();
  final scrolls = [
    for (var s = 0.0; s < most; s += 0.25) s,
    most,
    for (final c in plan.cards) ...[
      c.nameSet.top,
      c.nameSet.bottom,
      c.nameSet.top - seen,
      c.nameSet.bottom - seen,
    ],
    for (final r in kept) r.top,
  ];
  return !scrolls.any(
    (s) =>
        s >= 0 &&
        s <= most &&
        namesCut(plan, at: s).isEmpty &&
        kept.every((r) => r.top >= s - 0.02 && r.bottom <= s + seen + 0.02),
  );
}
