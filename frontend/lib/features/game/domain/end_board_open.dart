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
/// each one's first vote tag, it opens so, on the most votes, then with an edge
/// of a card at each end that hides one and a tag cut where a strand of votes
/// runs past an end (then on the most cards, then clear air at the edges), the
/// highest of equals: no wish below hides a name. Else, within the eave's cut,
/// the most it can show whole above the foot's lip: the hanged with what hangs
/// on them, the living Werewolves and the viewer's own card; else without the
/// viewer's; else with fewer of the Werewolves (the nearest the hanged stay),
/// then none; else the hanged's cards, the foot cutting the first vote tag on
/// each with [EndMetrics.tagShows] of it in view; else the hanged's cards alone;
/// else the same of the vote's dead (the Hunter's pick further down). The votes,
/// whole or cut, and then the cards show even where no card can be cut at the
/// eave for them; the pick's card gives way to whole votes there. All of these
/// but the hanged's cards and the top of their votes give way to one more name
/// or vote in view, then to those edges. Nobody hanged: at the top, but for a
/// name, a vote or an edge more, or a name cut there. A null [viewerId]: the
/// hanged alone, the same on every phone.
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

  final whole = [for (final c in cards) c.leaned];
  final strands = [
    for (final c in cards) (c.leaned, [for (final t in c.tags) t.rect]),
  ];
  double cut(Rect _) => EndMetrics.cutLeast;
  double cutTag(Rect tag) => tag.height * EndMetrics.tagShows;
  // What the eave and the foot hide at [s] and do not say: the ends that hide a
  // card and show no edge of one (a cut with less than [EndMetrics.cutLeast]
  // gone looks whole), any of which counts for more than all the strands of
  // votes that run past an end and show no tag cut there.
  int unsaid(double s) {
    final foot = s + seen;
    // [boxes] go on past the eave, or the foot, and none is cut there.
    bool eave(List<Rect> boxes, double Function(Rect) least) {
      final out = boxes.where((r) => r.top <= s - least(r) + 0.01);
      return out.isNotEmpty && out.every((r) => r.bottom < s + least(r) - 0.01);
    }

    bool under(List<Rect> boxes, double Function(Rect) least) {
      final out = boxes.where((r) => r.bottom >= foot + least(r) - 0.01);
      return out.isNotEmpty && out.every((r) => r.top > foot - least(r) + 0.01);
    }

    final bare = [
      for (final (card, tags) in strands) ...[
        eave(tags, cutTag) && tags.any((r) => r.top > s - cutTag(r) + 0.01),
        // A card cut or hidden by the foot says so itself.
        under(tags, cutTag) && !(card.bottom >= foot + cut(card) - 0.01),
      ],
    ].where((b) => b).length;
    final ends = [eave(whole, cut), under(whole, cut)].where((b) => b).length;
    return ends * (2 * cards.length + 1) + bare;
  }

  // The scrolls at which a name, a card or a tag comes to be cut at an end, or
  // no longer is.
  final turns = [
    for (final n in names)
      for (final e in [n.top, n.bottom]) ...[e, e - seen],
    for (final (card, tags) in strands)
      for (final (r, least) in [
        (card, cut(card)),
        for (final t in tags) (t, cutTag(t)),
      ])
        for (final e in [r.top + least, r.bottom - least]) ...[e, e - seen],
  ];
  // No scroll up to this one takes a name out of view at the eave.
  final unhidden = cards.map((c) => c.nameRect.top).fold(most, math.min);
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
  final friends = [
    for (final c in cards)
      if (!c.noOne) c.nameSet,
  ];
  // Clear of the lip's shadow.
  final tops = [
    for (final t in tagTops)
      t.topLeft & Size(t.width, t.height + EndMetrics.clear),
  ];
  final musts = [...hanged.map((c) => c.leaned), ...tops, ...friends];
  final votes = [for (final c in cards) ...c.tags.map((t) => t.rect)];
  bool shows(double s, Rect r, [double air = 0]) =>
      r.top - air >= s - 0.01 && r.bottom + air <= s + seen + 0.01;
  bool showsAll(double s, Iterable<Rect> boxes) =>
      boxes.every((r) => shows(s, r));
  int count(double s, List<Rect> boxes) =>
      boxes.where((r) => shows(s, r)).length;
  final tries = [
    for (final s in <double>{
      0,
      most,
      for (final r in [...musts, ...votes, ...whole, ...names])
        for (final air in [0.0, EndMetrics.clear]) ...[
          r.top - air,
          r.bottom + air - seen,
        ],
      ...turns,
      for (final r in whole) ...[
        r.top + 2,
        r.bottom - r.height * EndMetrics.cutSays,
      ],
    })
      if (s >= 0 && s <= most && !cutsName(s)) s,
  ];
  // Of [open], the ones with the most of the first of [by], of those the most
  // of the next, and so on; the highest of equals.
  double? best(Iterable<double> open, List<int Function(double s)> by) {
    var left = [...open];
    for (final of in by) {
      if (left.length < 2) break;
      final marks = left.map(of).toList();
      final top = marks.reduce(math.max);
      left = [
        for (final (i, s) in left.indexed)
          if (marks[i] == top) s,
      ];
    }
    return left.isEmpty ? null : left.reduce(math.min);
  }

  int told(double s) => count(s, votes);
  int said(double s) => -unsaid(s);
  int cardsWhole(double s) => count(s, whole);
  int named(double s) => count(s, friends);
  // The living Werewolves clear of the edges, beside all the hanged's votes.
  int wolvesToo(double s) {
    bool clear(Rect r) => shows(s, r, EndMetrics.clear);
    return hanged.every((c) => clear(c.reach)) ? wolves.where(clear).length : 0;
  }

  int eaveCuts(double s) =>
      hanged.isEmpty || s == 0 || cutFrom(s, s) != null ? 1 : 0;
  // The opening at [at], but for one that shows a hanged card whole where [at]
  // cuts one; else for more names and votes together (a name before a vote), or
  // as many with less [unsaid], with no hanged card, top of its votes, vote or
  // name less. A name that touches an edge gives way to votes on the hanged.
  double settled(double at) {
    List<Rect> here(List<Rect> boxes) =>
        boxes.where((r) => shows(at, r)).toList();
    final cardsHere = here(whole);
    double? fullest(List<Rect> held, {int names = 0, int votes = 0}) => best(
      tries.where(
        (s) => showsAll(s, held) && named(s) >= names && told(s) >= votes,
      ),
      [
        (s) => named(s) + told(s),
        named,
        said,
        wolvesToo,
        eaveCuts,
        (s) => count(s, cardsHere),
        cardsWhole,
      ],
    );
    // The Hunter's pick gives way to a vote.
    final dead = [
      for (final c in hanged)
        if (!c.pickedByHunter || shows(at, c.leaned)) c.leaned,
    ];
    if (!showsAll(at, dead)) {
      for (final hung in [tops, tagTops, <Rect>[]]) {
        if (fullest([...dead, ...hung]) case final s?) return s;
      }
    }
    final more = fullest(
      here([...dead, ...tops, ...tagTops]),
      names: here([
        for (final c in cards)
          if (!c.noOne) hanged.isEmpty ? c.nameSet : c.nameRect,
      ]).length,
      votes: told(at),
    );
    if (more == null) return at;
    return named(more) > named(at) ||
            told(more) > told(at) ||
            said(more) > said(at)
        ? more
        : at;
  }

  // [at], or, at a table of [EndMetrics.manyFriends] or more (never all in view),
  // where friends are hidden above it by a clean edge, the best that
  // cuts a card there with [EndMetrics.cutSays] of it in view: nobody looks for
  // a friend a clean edge hides. For that sign the foot may cut votes (a tag
  // cut there says there is more), never hide a name in view, a hanged card or
  // the top of its votes.
  double signed(double at) {
    double shown(EndCard c, double s) =>
        c.nameSet.bottom <= s + 0.01 ? c.leaned.bottom - s : 0;
    if (friends.length < EndMetrics.manyFriends ||
        !cards.any((c) => !c.noOne && c.nameSet.bottom <= at + 0.01) ||
        cards.any((c) => shown(c, at) >= EndMetrics.cutLeast - 0.01)) {
      return at;
    }
    final kept = [
      for (final r in [...hanged.map((c) => c.leaned), ...tagTops, ...friends])
        if (shows(at, r)) r,
    ];
    return best(
          tries.where(
            (s) =>
                showsAll(s, kept) &&
                told(s) >= told(at) &&
                cards.any((c) => shown(c, s) >= EndMetrics.cutLeast - 0.01),
          ),
          [
            named,
            told,
            (s) => cards.map((c) => shown(c, s)).fold(0.0, math.max).round(),
          ],
        ) ??
        at;
  }

  if (hanged.isEmpty) {
    final open = [
      0.0,
      unhidden,
      for (final s in turns)
        if (s > 0 && s < unhidden) s,
    ].where((s) => !cutsName(s)).toList()..sort();
    // Every scroll up to there cuts a name: the first past it that cuts none
    // and keeps every name and vote the top shows, or the top after all.
    if (open.isEmpty) {
      final shown = [...friends, ...votes].where((r) => shows(0, r)).toList();
      final clean = tries.where((s) => showsAll(s, shown));
      return settled(clean.isEmpty ? 0 : clean.reduce(math.min));
    }
    final least = open.map(unsaid).reduce(math.min);
    return settled(open.firstWhere((s) => unsaid(s) == least));
  }
  // Every name fits: so, on the most votes, then the least [unsaid], then the
  // most cards, then air at the edges.
  final every = best(tries.where((s) => showsAll(s, musts)), [
    told,
    said,
    cardsWhole,
    (s) => musts.every((r) => shows(s, r, EndMetrics.clear)) ? 1 : 0,
  ]);
  if (every != null) return every;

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
        return signed(settled(s));
      }
    }
    if (cutFrom(from, to) case final s?) return signed(settled(s));
    if (uncut) {
      if (wholeNames(from, to) case final s?) return signed(settled(s));
    }
  }
  // Nothing shows them whole with a card cut above: the vote's first dead as
  // high as a cut lets them stand (or the top).
  final first = voted.isEmpty ? hanged.first : voted.first;
  final to = math.min(first.leaned.top - EndMetrics.clear, most);
  return signed(
    settled(cutFrom(0, to, last: true) ?? wholeNames(0, to, last: true) ?? 0),
  );
}

/// What a board shows as it opens, for each player looking at it in turn.
extension type Shown._(List<List<int>> _seats) {
  /// As many hanged cards, names and votes whole as [other] for every one of
  /// them, and no more names cut.
  bool noLessThan(Shown other) => _seats.indexed.every(
    (seat) => seat.$2.indexed.every((n) => n.$2 >= other._seats[seat.$1][n.$1]),
  );
}

/// The [Shown] of [cards], laid on a board that scrolls.
Shown shownTo(List<EndCard> cards, double view, double boardHeight) {
  final seen = view - EndMetrics.lip;
  final seats = [
    for (final c in cards)
      if (!c.noOne) c.id,
  ]..sort();
  return Shown._([
    for (final id in seats)
      () {
        final top = openingOf(cards, id, view, boardHeight);
        final foot = top + seen;
        bool whole(Rect r) => r.top >= top - 0.01 && r.bottom <= foot + 0.01;
        bool cut(Rect r) =>
            [top, foot].any((e) => r.top < e - 0.01 && r.bottom > e + 0.01);
        return [
          cards.where((c) => c.hanged && whole(c.leaned)).length,
          cards.where((c) => !c.noOne && whole(c.nameSet)).length,
          cards.expand((c) => c.tags).where((t) => whole(t.rect)).length,
          -cards.where((c) => cut(c.nameSet)).length,
        ];
      }(),
  ]);
}
