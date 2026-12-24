import 'dart:math' as math;
import 'dart:ui';

import '../../../design_system/models/role.dart';
import 'end_board_cards.dart';
import 'end_board_metrics.dart';

// Where a board that scrolls opens (docs/specs/frontend/end-board.md, section
// 3, rule 9), once every card is placed. Pure arithmetic on rectangles.

/// The scroll a board that scrolls opens at. Opened down the board at all, the
/// eave cuts a card, at least [EndMetrics.cutLeast] of it showing, as the lip
/// cuts one below: more above. Neither edge ever cuts through a name. Where
/// every player's name can be in view with the hanged's cards and the top of
/// each one's first vote tag, it opens so, on the most of their votes (then
/// cards, then clear air at the edges), the highest of equals: no wish below
/// hides a name. Else, within the eave's cut, the most it can show whole above
/// the foot's lip: the hanged with what hangs on them, the living Werewolves
/// and the viewer's own card; else without the viewer's; else with fewer of the
/// Werewolves (the nearest the hanged stay), then none; else the hanged's
/// cards, the foot cutting the first vote tag on each with
/// [EndMetrics.tagShows] of it in view; else the hanged's cards alone; else the
/// same of the vote's dead (the Hunter's pick further down). The votes, whole
/// or cut, and then the cards show even where no card can be cut at the eave
/// for them; the pick's card gives way to whole votes there. 0 when they are in
/// view at the top. A null [viewerId]: the hanged alone, the same on every
/// phone.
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
  final seen = view - EndMetrics.lip;
  final most = math.max(0.0, boardHeight - view);
  final names = [for (final c in cards) c.nameSet];
  bool cutsName(double s) => names.any(
    (n) => [s, s + seen].any((e) => n.top < e - 0.01 && n.bottom > e + 0.01),
  );
  // The least scroll from [from] to [to] (the most, [last]) at which neither
  // edge cuts through a name.
  double? wholeNames(double from, double to, {bool last = false}) {
    if (from > to) return null;
    final tries = [
      from,
      to,
      for (final n in names)
        for (final s in [n.top, n.bottom, n.top - seen, n.bottom - seen])
          if (s > from && s < to) s,
    ]..sort();
    return (last ? tries.reversed : tries)
        .where((s) => !cutsName(s))
        .firstOrNull;
  }

  // No scroll up to this one takes a name out of view at the eave.
  final unhidden = cards.map((c) => c.nameRect.top).fold(most, math.min);
  if (hanged.isEmpty) return wholeNames(0, unhidden) ?? 0;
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
  // cuts a card, under its name, enough of it showing to read as a card.
  double? cutFrom(double from, double to, {bool last = false}) {
    double? best;
    for (final c in cards) {
      final a = math.max(from, c.leaned.top + 2);
      final b = math.min(to, c.leaned.bottom - EndMetrics.cutLeast);
      final s = wholeNames(a, b, last: last);
      if (s == null) continue;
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
  final reach = range(hanged.map((c) => c.reach));
  final musts = [
    ...hanged.map((c) => c.leaned),
    // Clear of the lip's shadow.
    for (final t in tagTops)
      t.topLeft & Size(t.width, t.height + EndMetrics.clear),
    for (final c in cards)
      if (!c.noOne) c.nameRect,
  ];
  final votes = [for (final c in hanged) ...c.tags.map((t) => t.rect)];
  final whole = [for (final c in cards) c.leaned];
  bool shows(double s, Rect r, [double air = 0]) =>
      r.top - air >= s - 0.01 && r.bottom + air <= s + seen + 0.01;
  // Of the openings that show all [musts] and cut no name, the one with the
  // most votes whole, then cards, then air at the edges; the highest of equals.
  double? mostVotes(List<Rect> musts) {
    List<double>? best;
    for (final s in <double>{
      0,
      most,
      for (final r in [...musts, ...votes, ...whole, ...names])
        for (final air in [0.0, EndMetrics.clear]) ...[
          r.top - air,
          r.bottom + air - seen,
        ],
    }) {
      if (s < 0 || s > most || cutsName(s)) continue;
      if (!musts.every((r) => shows(s, r))) continue;
      final score = [
        votes.where((r) => shows(s, r)).length.toDouble(),
        whole.where((r) => shows(s, r)).length.toDouble(),
        musts.every((r) => shows(s, r, EndMetrics.clear)) ? 1.0 : 0.0,
        -s,
      ];
      final at = best == null
          ? 1
          : [
              for (final (i, v) in score.indexed) v.compareTo(best[i]),
            ].firstWhere((d) => d != 0, orElse: () => 0);
      if (at > 0) best = score;
    }
    return best == null ? null : -best.last;
  }

  if (mostVotes(musts) case final s?) return s;
  // Where not every name fits: the wish at [at], unless a vote more can be
  // whole without hiding a name it shows.
  double settled(double at) {
    int told(double s) => votes.where((r) => shows(s, r)).length;
    final more = mostVotes([
      for (final r in musts)
        if (shows(at, r)) r,
    ]);
    return more != null && told(more) > told(at) ? more : at;
  }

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
    (reach, uncut: true),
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
    if (from <= 0) {
      if (wholeNames(0, math.min(unhidden, to)) case final s?) {
        return settled(s);
      }
    }
    if (cutFrom(from, to) case final s?) return settled(s);
    if (uncut) if (wholeNames(from, to) case final s?) return settled(s);
  }
  // Nothing shows them whole with a card cut above: the vote's first dead as
  // high as a cut lets them stand (or the top).
  final first = voted.isEmpty ? hanged.first : voted.first;
  final to = math.min(first.leaned.top - EndMetrics.clear, most);
  return settled(
    cutFrom(0, to, last: true) ?? wholeNames(0, to, last: true) ?? 0,
  );
}
