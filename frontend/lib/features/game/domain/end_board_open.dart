import 'dart:math' as math;
import 'dart:ui';

import '../../../design_system/models/role.dart';
import 'end_board_cards.dart';
import 'end_board_metrics.dart';

// Where a board that scrolls opens (docs/specs/frontend/end-board.md, section
// 3, rule 9), once every card is placed. Pure arithmetic on rectangles.

/// The scroll a board that scrolls opens at. Opened down the board at all,
/// the eave cuts a card, at least [EndMetrics.cutLeast] of it showing, as the
/// lip cuts one below: more above. Within that, the most it can show whole
/// above the foot's lip: the hanged with what hangs on them, the living
/// Werewolves and the viewer's own card; else without the viewer's; else with
/// fewer of the Werewolves (the nearest the hanged stay), then none; else the
/// hanged with what hangs on them; else the hanged's cards, the foot cutting
/// the first vote tag on each with [EndMetrics.tagShows] of it in view; else
/// the hanged's cards alone; else the same of the vote's dead (the Hunter's
/// pick further down). The votes, whole or cut, and then the cards show even
/// where no card can be cut at the eave for them; the pick's card gives way to
/// whole votes there. 0 when they are in view at the top. A null [viewerId]:
/// the hanged alone, the same on every phone.
double openingOf(
  List<EndCard> cards,
  int? viewerId,
  double view,
  double boardHeight,
) {
  final hanged = [
    for (final c in cards)
      if (c.hanged) c,
  ];
  if (hanged.isEmpty) return 0;
  final seen = view - EndMetrics.lip;
  final most = math.max(0.0, boardHeight - view);
  // The scrolls that show [boxes] whole: from [lo] to [hi].
  ({double lo, double hi}) range(Iterable<Rect> boxes) => (
    lo:
        boxes.map((r) => r.bottom).fold(0.0, math.max) +
        EndMetrics.clear -
        seen,
    hi:
        boxes.map((r) => r.top).fold(double.infinity, math.min) -
        EndMetrics.clear,
  );
  final you = [
    for (final c in cards)
      if (c.id == viewerId)
        c.sealRect == null ? c.leaned : c.leaned.expandToInclude(c.sealRect!),
  ];
  // The least scroll from [from] to [to] (the most, [last]) at which the eave
  // cuts a card, enough of it showing to read as a card.
  double? cutFrom(double from, double to, {bool last = false}) {
    double? best;
    for (final c in cards) {
      final a = math.max(from, c.leaned.top + 2);
      final b = math.min(to, c.leaned.bottom - EndMetrics.cutLeast);
      if (a > b) continue;
      final s = last ? b : a;
      if (best == null || (last ? s > best : s < best)) best = s;
    }
    return best;
  }

  // The Werewolves who got away, those nearest the hanged first.
  final wolves = [
    for (final c in cards.reversed)
      if (!c.noOne && !c.hanged && c.face == RoleId.werewolf) c.leaned,
  ];
  final voted = hanged.where((c) => !c.pickedByHunter);
  // The least that shows of the first tag on each of the vote's dead.
  final tagTops = [
    for (final c in voted)
      if (c.firstTag case final t?)
        t.topLeft & Size(t.width, t.height * EndMetrics.tagShows),
  ];
  final all = range(hanged.map((c) => c.leaned));
  final allTops = range([...hanged.map((c) => c.leaned), ...tagTops]);
  // What to show, most first; [uncut]: even with no card cut at the eave. The
  // vote's dead with every vote come before the Hunter's pick with votes cut,
  // but for the eave's cut.
  final ranges = [
    for (var n = wolves.length; n >= 0; n--) ...[
      (
        range([...hanged.map((c) => c.reach), ...wolves.take(n), ...you]),
        uncut: false,
      ),
      if (n > 0)
        (
          range([...hanged.map((c) => c.reach), ...wolves.take(n)]),
          uncut: true,
        ),
    ],
    (range(hanged.map((c) => c.reach)), uncut: true),
    (allTops, uncut: false),
    (range(voted.map((c) => c.reach)), uncut: true),
    (allTops, uncut: true),
    (all, uncut: false),
    (range([...voted.map((c) => c.leaned), ...tagTops]), uncut: true),
    (all, uncut: true),
    (range(voted.map((c) => c.leaned)), uncut: true),
  ];
  for (final ((:lo, :hi), :uncut) in ranges) {
    final from = math.max(0.0, lo), to = math.min(hi, most);
    if (from > to + 1e-9) continue;
    // In view at the top: nothing above.
    if (from <= 0) return 0;
    if (cutFrom(from, to) case final s?) return s;
    if (uncut) return from;
  }
  // Nothing shows them all: the vote's first dead whole, as high as a cut lets
  // them stand; in a window lower than their card, its top at the eave, the
  // name and the face in view.
  final first = voted.isEmpty ? hanged.first : voted.first;
  final to = math.max(0.0, math.min(first.leaned.top - EndMetrics.clear, most));
  final from = first.leaned.bottom + EndMetrics.clear - seen;
  return cutFrom(math.min(math.max(0, from), to), to, last: true) ?? to;
}
