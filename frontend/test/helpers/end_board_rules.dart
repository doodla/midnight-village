import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/features/game/domain/end_board.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';

import 'end_names_cut.dart';

// The end board's rules as checks on a plan (docs/specs/frontend/end-board.md,
// section 3, rule 9), shared by the domain tests (the stand-in measure,
// `end_board_plans.dart`) and the screen sweep on the real
// fonts (`endBoardSweep` in `test_screens/end_board_pages.dart`), so the two can never disagree silently:
// - the hard rule: what hangs on a card covers no other card and no name,
//   a stamp no role, the Hunter's slip no name, role or stamp and never far
//   from its twine, a card hung crooked no other card ([coverFaults]),
//   checked here on its own, not by the app's own check;
// - six or fewer give up nothing: a board of six or fewer that scrolls stands
//   at the tightest fit step whose pieces cover nothing ([expectGaveUpNothing]);
// - the opening rule ([expectOpensByTheRule]), and the votes on the hanged
//   whole or cut by the foot, never out of sight ([votesOutOfSight]).

/// Every way a piece of [plan] breaks the hard rule, in words; empty when it
/// keeps it.
List<String> coverFaults(EndBoardPlan plan) {
  final faults = <String>[];
  for (final a in plan.cards) {
    final hung = <(String, Rect)>[
      if (a.dealtRect != null) ('dealt card', a.dealtRect!),
      if (a.ribbonRect != null) ('ribbon', a.ribbonRect!),
      if (a.sealRect != null) ('seal', a.sealRect!),
      if (a.pin != null) ('pin', a.pin!),
      if (a.wordDrawn != null) ('stamp', a.wordDrawn!),
      for (final t in a.tags) ('tag of ${t.name}', t.rect),
    ];
    // Its stamp on its own card: clear of its name and its role's strip
    // (the three turn together), and of the seal, ribbon and dealt card
    // pinned over it.
    if (a.wordRect case final word?) {
      if (word.overlaps(a.stripUpright)) {
        faults.add('${a.name}\'s stamp covers its role');
      }
      if (word.overlaps(a.nameText)) {
        faults.add('${a.name}\'s stamp covers its name');
      }
      for (final (what, part) in [
        ('seal', a.sealRect),
        ('ribbon', a.ribbonDrawn),
        ('dealt card', a.dealtRect),
      ]) {
        if (part != null && part.overlaps(a.wordDrawn!)) {
          faults.add('${a.name}\'s $what covers its stamp');
        }
      }
    }
    for (final b in plan.cards) {
      if (a.id != b.id && a.crookedLeaned.overlaps(b.lies.deflate(1))) {
        faults.add('${a.name}, crooked, covers ${b.name}');
      }
    }
    for (final (what, rect) in hung) {
      for (final b in plan.cards) {
        if (a.id == b.id) {
          // A tag, a seal or a ribbon never covers its own name.
          if (what != 'dealt card' &&
              what != 'pin' &&
              what != 'stamp' &&
              rect.overlaps(a.nameText)) {
            faults.add('${a.name}\'s $what covers its name');
          }
          continue;
        }
        if (rect.overlaps(b.lies)) {
          faults.add('${a.name}\'s $what covers ${b.name}');
        }
        if (what.startsWith('tag') &&
            b.tags.any((t) => rect.overlaps(t.rect))) {
          faults.add('${a.name}\'s $what covers a tag of ${b.name}');
        }
      }
    }
    // A strand hangs in its card's column, every tag clear of the next.
    for (final t in a.tags) {
      for (final u in a.tags) {
        if (!identical(t, u) && t.rect.overlaps(u.rect)) {
          faults.add('${t.name}\'s and ${u.name}\'s tags touch');
        }
      }
      if (t.rect.left < a.column.left - 0.01 ||
          t.rect.right > a.column.right + 0.01) {
        faults.add('${t.name}\'s tag leaves ${a.name}\'s column');
      }
    }
  }
  for (final pick in plan.picks) {
    final slip = pick.slip;
    final hunter = plan.cards.firstWhere((c) => c.id == pick.hunterId);
    final chosen = plan.cards.firstWhere((c) => c.id == pick.pickId);
    final twine = hunter.rect
        .expandToInclude(chosen.rect)
        .inflate(EndMetrics.slipReach + 0.5);
    if (!twine.contains(slip.center)) {
      faults.add('the Hunter\'s slip is far from its twine: $slip');
    }
    for (final c in plan.cards) {
      if (slip.overlaps(c.nameText)) {
        faults.add('the Hunter\'s slip covers ${c.name}\'s name');
      }
      if (c.tags.any((t) => slip.overlaps(t.rect))) {
        faults.add('the Hunter\'s slip covers a tag of ${c.name}');
      }
      if (c.id != pick.hunterId &&
          c.id != pick.pickId &&
          slip.overlaps(c.lies)) {
        faults.add('the Hunter\'s slip covers ${c.name}');
      }
      for (final (what, part) in [
        ('role', c.noOne ? null : c.stripRect),
        ('stamp', c.wordDrawn),
        ('seal', c.sealRect),
        ('ribbon', c.ribbonDrawn),
        ('pin', c.pin),
      ]) {
        if (part != null && slip.overlaps(part)) {
          faults.add('the Hunter\'s slip covers ${c.name}\'s $what');
        }
      }
    }
    if (slip.left < 0 ||
        slip.right > plan.boardWidth ||
        slip.top < 0 ||
        slip.bottom > plan.boardHeight - EndMetrics.lip) {
      faults.add('the Hunter\'s slip leaves the board: $slip');
    }
  }
  return faults;
}

/// Six or fewer fit one screen as far as they can: IF a board of six or
/// fewer scrolls, THEN every fit step tighter than its own would break the
/// hard rule (it gave up nothing it could have given).
void expectGaveUpNothing(EndBoardPlan plan, {String name = ''}) {
  if (plan.cards.length > EndMetrics.fitsUpTo || !plan.scrolls) return;
  final tighter = EndFit.levels.skip(EndFit.levels.indexOf(plan.fit) + 1);
  expect(
    plan.refused.map((p) => p.fit),
    tighter,
    reason: '$name scrolls at ${plan.fit} without trying the steps after it',
  );
  for (final p in plan.refused) {
    expect(
      coverFaults(p),
      isNotEmpty,
      reason: '$name scrolls at ${plan.fit}, yet ${p.fit} covers nothing',
    );
  }
}

/// The opening rule. A board that does not scroll opens at its top. One that
/// scrolls hides nothing it could show for nothing ([_expectHidesNothingFree]).
/// Where it can show every player's name with the hanged's cards and the top
/// of their votes it does: with the most of the votes whole that any such
/// opening has, then an edge at each end that hides something ([unsaid]), then
/// the most cards, then the clear air at the edges, and as high as that allows.
/// Else it shows whole, above the foot's lip, the most of this list that some
/// opening can with no name and no vote less: the hanged with what hangs on
/// them, the living Werewolves and your card; the same without your card; with
/// fewer of the Werewolves (those nearest the hanged stay) and your card, then
/// without it;
/// the hanged with what hangs on them and your card; the hanged with what hangs
/// on them; the hanged's cards with the top of each one's first tag
/// ([_firstTagCut]); the hanged's cards; the same three of the vote's dead
/// alone. Opened down the board at all it has a card cut by the eave, at least
/// [EndMetrics.cutLeast] of it showing (more above), wherever an opening that
/// shows the same has one to cut. Where none has, who voted for whom still
/// comes first, then the hanged's cards; and there the votes whole on the
/// vote's dead come before the Hunter's pick with votes cut.
void expectOpensByTheRule(EndBoardPlan plan, {String name = ''}) {
  final top = plan.initialScroll;
  final most = plan.boardHeight - plan.viewHeight;
  expect(top, greaterThanOrEqualTo(0), reason: name);
  expect(top, lessThanOrEqualTo(most + 0.01), reason: name);
  if (!plan.scrolls) {
    expect(top, 0, reason: name);
    return;
  }
  final seen = plan.viewHeight - EndMetrics.lip;
  bool wholeNames(double s) => !plan.cards.any(
    (c) => [
      s,
      s + seen,
    ].any((e) => c.nameSet.top < e - 0.02 && c.nameSet.bottom > e + 0.02),
  );
  expect(
    wholeNames(top) || cleanCostsOne(plan),
    isTrue,
    reason: '$name: an edge cuts a name',
  );
  _expectHidesNothingFree(plan, name);
  bool cutAt(double s) => plan.cards.any(
    (c) =>
        c.leaned.top <= s - 2 + 0.01 &&
        c.leaned.bottom >= s + EndMetrics.cutLeast - 0.01,
  );
  // Whole in the window at scroll [s], [EndMetrics.clear] inside its edges,
  // give or take [slack].
  bool inView(double s, Rect r, {double slack = 0.5}) =>
      r.top >= s + EndMetrics.clear - slack &&
      r.bottom <=
          s + plan.viewHeight - EndMetrics.lip - EndMetrics.clear + slack;
  // The openings that show all of [boxes], a card cut by the eave or at the top:
  // every half pixel is tried, and every one at which an edge meets a box, a
  // name or a card, however narrow the room between them.
  final edges = {
    for (final c in plan.cards) ...[
      c.nameSet.top,
      c.nameSet.bottom,
      c.nameSet.top - seen,
      c.nameSet.bottom - seen,
      c.leaned.top + 2,
      c.leaned.bottom - EndMetrics.cutLeast,
    ],
  };
  Iterable<double> showing(List<Rect> boxes, {bool uncut = false}) =>
      [
        for (var s = 0.0; s < most; s += 0.5) s,
        most,
        for (final s in [
          ...edges,
          for (final r in boxes) ...[
            r.top - EndMetrics.clear,
            r.bottom + EndMetrics.clear - seen,
          ],
        ])
          if (s > 0 && s < most) s,
      ].where(
        (s) =>
            (s == 0 || uncut || cutAt(s)) &&
            wholeNames(s) &&
            boxes.every((r) => inView(s, r, slack: 0)),
      );

  final first = plan.cards.map((c) => c.nameRect.top).reduce(math.min);
  final cut = top <= first || cutAt(top);
  final hanged = plan.cards.where((c) => c.hanged).toList();
  final bare = unsaid(plan);
  // How many of [boxes] are whole in the window at scroll [s].
  int whole(double s, Iterable<Rect> boxes, {double slack = 0}) => boxes
      .where((r) => r.top >= s - slack && r.bottom <= s + seen + slack)
      .length;
  final votes = [for (final c in plan.cards) ...c.tags.map((t) => t.rect)];
  final friends = _friends(plan);
  final told = whole(top, votes, slack: 0.02);
  final named = whole(top, friends, slack: 0.02);
  if (hanged.isEmpty) {
    // As high as it stands with nothing hidden above, but to win something.
    if (top <= first) return;
    for (final s in [for (var s = 0.0; s < first; s += 0.25) s, first]) {
      expect(
        !wholeNames(s) ||
            whole(s, friends) < named ||
            whole(s, votes) < told ||
            unsaid(plan, at: s) > bare,
        isTrue,
        reason: '$name: it shows as much at $s, over $top',
      );
    }
    return;
  }
  final voted = hanged.where((c) => !c.pickedByHunter);
  final firstTags = [...voted.expand(_firstTagCut)];
  final everyName = [
    // Clear of the lip's shadow, as [votesOutOfSight] counts it.
    for (final r in firstTags)
      Rect.fromLTRB(r.left, r.top, r.right, r.bottom + EndMetrics.clear),
    ...hanged.map((c) => c.leaned),
    ...friends,
  ];
  final all = [for (final c in plan.cards) c.leaned];
  final open = [
    for (final s in [
      for (var s = 0.0; s < most; s += 0.25) s,
      most,
      for (final r in [...everyName, ...votes, ...all]) ...[
        r.top,
        r.bottom - seen,
      ],
    ])
      if (s >= 0 &&
          s <= most &&
          wholeNames(s) &&
          whole(s, everyName) == everyName.length)
        s,
  ];
  if (open.isNotEmpty) {
    expect(
      whole(top, everyName, slack: 0.02),
      everyName.length,
      reason: '$name: it could show every name, and does not (at $top)',
    );
    final shown = whole(top, all, slack: 0.02);
    for (final s in open) {
      final (t, c) = (whole(s, votes), whole(s, all));
      if (t == told && unsaid(plan, at: s) > bare) continue;
      expect(
        t < told || t == told && c <= shown,
        isTrue,
        reason:
            '$name: at $s it shows $t votes and $c cards, and it opens at '
            '$top with $told and $shown',
      );
      bool airy(double at, double slack) => everyName.every(
        (r) =>
            r.top >= at + EndMetrics.clear - slack &&
            r.bottom <= at + seen - EndMetrics.clear + slack,
      );
      if (s < top - 0.02 && t == told && c == shown) {
        expect(
          airy(top, 0.02) && !airy(s, 0),
          isTrue,
          reason: '$name: it shows as much higher up, at $s, not only at $top',
        );
      }
    }
    return;
  }
  final you = plan.cards.firstWhere((c) => c.you);
  final yours = you.sealRect == null
      ? you.leaned
      : you.leaned.expandToInclude(you.sealRect!);
  final cards = [...hanged.map((c) => c.leaned)];
  final tops = [...cards, ...firstTags];
  final reach = [...hanged.map((c) => c.reach)];
  final wolves = [
    for (final c in plan.cards.reversed)
      if (!c.noOne && !c.hanged && c.face == RoleId.werewolf) c.leaned,
  ];
  // [uncut]: it opens so even with no card to cut at the eave.
  for (final (what, boxes, uncut) in [
    for (var n = wolves.length; n > 0; n--) ...[
      (
        'the hanged, $n living Werewolves and your card',
        [...reach, ...wolves.take(n), yours],
        false,
      ),
      (
        'the hanged and $n living Werewolves',
        [...reach, ...wolves.take(n)],
        true,
      ),
    ],
    ('the hanged and your card', [...reach, yours], false),
    ('the hanged and their tags', reach, true),
    ('the hanged and the top of their first tags', tops, false),
    ('the vote\'s dead and their tags', [...voted.map((c) => c.reach)], true),
    ('the hanged and the top of their first tags', tops, true),
    ('the hanged', cards, false),
    (
      'the vote\'s dead and the top of their first tags',
      [...voted.map((c) => c.leaned), ...voted.expand(_firstTagCut)],
      true,
    ),
    ('the hanged', cards, true),
    ('the vote\'s dead', [...voted.map((c) => c.leaned)], true),
  ]) {
    final withCut = showing(boxes).isNotEmpty;
    final ways = showing(
      boxes,
      uncut: !withCut,
    ).where((s) => _signed(plan, s) || !_signed(plan, top));
    if (ways.isEmpty || !withCut && !uncut) continue;
    // A way to show it whole is worse where it hides a hanged card whole here,
    // shows fewer names or fewer votes, or as many and leaves more unsaid.
    bool worse(double s) {
      final there = whole(s, votes, slack: 0.02);
      return whole(s, cards) < whole(top, cards, slack: 0.02) ||
          whole(s, friends) < named ||
          there < told ||
          there == told && unsaid(plan, at: s) > bare;
    }

    // For a name, a vote or an edge more it need not be whole; for an edge,
    // whole cards come before the air.
    final says = ways.any((s) => unsaid(plan, at: s) > bare);
    if (ways.every(worse)) return;
    final shown = whole(top, all, slack: 0.02);
    final gained = ways.every(
      (s) => worse(s) || says && whole(s, all, slack: 0.02) < shown,
    );
    expect(
      boxes.every(
        (r) => inView(top, r, slack: gained ? EndMetrics.clear + 0.02 : 0.5),
      ),
      isTrue,
      reason: '$name: it could show $what whole, and does not (at $top)',
    );
    expect(
      cut || !withCut || gained,
      isTrue,
      reason: '$name: opened down the board with no card cut by the eave',
    );
    return;
  }
  final cutToo = [for (var s = 0.0; s < most; s += 0.25) s, most].any(
    (s) =>
        cutAt(s) &&
        wholeNames(s) &&
        whole(s, cards) >= whole(top, cards, slack: 0.02) &&
        whole(s, friends) >= named &&
        whole(s, votes) >= told &&
        unsaid(plan, at: s) <= bare,
  );
  expect(
    cut || !cutToo,
    isTrue,
    reason: '$name: opened with no card cut by the eave',
  );
}

/// At a table of [EndMetrics.manyFriends] or more: at [s] the roof cuts a card
/// whose name it hides, [EndMetrics.cutSays] of it in view. The sign that there
/// are friends above comes before votes and all that is not a name in view, a
/// hanged card or the top of its votes.
bool _signed(EndBoardPlan plan, double s) =>
    _friends(plan).length >= EndMetrics.manyFriends &&
    plan.cards.any(
      (c) =>
          c.nameSet.bottom <= s + 0.02 &&
          (c.leaned.bottom - s) / c.leaned.height >= EndMetrics.cutSays - 0.01,
    );

/// Each friend's name as it is set on their card.
List<Rect> _friends(EndBoardPlan plan) => [
  for (final c in plan.cards)
    if (!c.noOne) c.nameSet,
];

/// [plan], opened at [scroll] instead.
EndBoardPlan openedAt(EndBoardPlan plan, double scroll) => EndBoardPlan(
  banner: plan.banner,
  cards: plan.cards,
  rows: plan.rows,
  picks: plan.picks,
  centre: plan.centre,
  foot: plan.foot,
  screen: plan.screen,
  boardWidth: plan.boardWidth,
  boardTop: plan.boardTop,
  viewHeight: plan.viewHeight,
  boardHeight: plan.boardHeight,
  scrolls: plan.scrolls,
  growth: plan.growth,
  lantern: plan.lantern,
  light: plan.light,
  nobodyHanged: plan.nobodyHanged,
  initialScroll: scroll,
  fit: plan.fit,
  refused: plan.refused,
  nightOnly: plan.nightOnly,
  nightMore: plan.nightMore,
);

/// What a board that scrolls may never do, read off its own geometry at every
/// quarter of a pixel and wherever an edge meets something: hide a card the
/// vote hanged where another opening shows them all whole; or, against one that
/// hides no hanged card and no top of the votes on one in view here, show fewer
/// names on as many whole votes, or the same names on fewer votes, or on as
/// many and leave more [unsaid]. Fewer votes for more names is no fault.
void _expectHidesNothingFree(EndBoardPlan plan, String name) {
  final top = plan.initialScroll;
  final most = plan.boardHeight - plan.viewHeight;
  final seen = plan.viewHeight - EndMetrics.lip;
  List<Rect> whole(double s, List<Rect> boxes, {double slack = 0.01}) => [
    for (final r in boxes)
      if (r.top >= s - slack && r.bottom <= s + seen + slack) r,
  ];
  final hanged = [
    for (final c in plan.cards)
      if (c.hanged) c.leaned,
  ];
  final voted = [
    for (final c in plan.cards)
      if (c.hanged && !c.pickedByHunter) c.leaned,
  ];
  final friends = _friends(plan);
  final votes = [for (final c in plan.cards) ...c.tags.map((t) => t.rect)];
  final tops = [
    for (final c in plan.cards)
      if (c.hanged && !c.pickedByHunter)
        for (final r in _firstTagCut(c))
          Rect.fromLTRB(r.left, r.top, r.right, r.bottom + EndMetrics.clear),
  ];
  final scrolls = [
    for (final s in [
      for (var s = 0.0; s < most; s += 0.25) s,
      most,
      for (final r in [...hanged, ...friends, ...votes, ...tops]) ...[
        r.top,
        r.bottom - seen,
      ],
    ])
      if (s >= 0 &&
          s <= most &&
          !plan.cards.any(
            (c) => [s, s + seen].any(
              (e) => c.nameSet.top < e - 0.01 && c.nameSet.bottom > e + 0.01,
            ),
          ))
        s,
  ];
  String said(double s) =>
      '${whole(s, friends).length} names, ${whole(s, votes).length} votes, '
      '${whole(s, hanged).length} of ${hanged.length} hanged cards and '
      '${unsaid(plan, at: s)} unsaid';
  final cards = whole(top, hanged, slack: 0.02);
  final named = whole(top, friends, slack: 0.02);
  final told = whole(top, votes, slack: 0.02).length;
  final seenTops = whole(top, tops, slack: 0.02);
  final bare = unsaid(plan);
  for (final s in scrolls) {
    final there = whole(s, hanged).toSet();
    if (there.containsAll(voted) && !cards.toSet().containsAll(voted)) {
      fail(
        '$name: at $s it shows ${said(s)}; it opens at $top, a hanged card cut, '
        'with ${said(top)}',
      );
    }
    if (!there.containsAll(cards) ||
        !whole(s, tops).toSet().containsAll(seenTops)) {
      continue;
    }
    // A clean edge over hidden friends is no better than one that says so.
    if (_signed(plan, top) && !_signed(plan, s)) continue;
    final names = whole(s, friends).toSet();
    final whats = whole(s, votes).length;
    if (whats < told) continue;
    if (names.length > named.length) {
      fail(
        '$name: at $s it shows ${names.length} names, not ${named.length}: '
        '${said(s)}; it opens at $top with ${said(top)}',
      );
    }
    if (!names.containsAll(named)) continue;
    if (whats > told || unsaid(plan, at: s) < bare) {
      fail(
        '$name: at $s, no name less, it shows ${said(s)}; it opens at $top '
        'with ${said(top)}',
      );
    }
  }
}

/// The tag on [c] that hangs highest; null when no one voted for them.
EndTag? _firstTag(EndCard c) => c.tags.isEmpty
    ? null
    : c.tags.reduce((a, b) => b.rect.top < a.rect.top ? b : a);

/// The least of [_firstTag] that must show when the votes do not fit
/// ([EndMetrics.tagShows]).
Iterable<Rect> _firstTagCut(EndCard c) => [
  if (_firstTag(c)?.rect case final r?)
    Rect.fromLTWH(r.left, r.top, r.width, r.height * EndMetrics.tagShows),
];

/// The vote's dead with no vote to be seen as [plan] opens: no tag of theirs
/// whole, nor one cut by the foot with [EndMetrics.tagShows] of it over the
/// foot's lip and shadow. Then the foot looks like the end of the board. Each
/// with how much of the first tag shows.
List<String> votesOutOfSight(EndBoardPlan plan) {
  if (!plan.scrolls) return const [];
  final top = plan.initialScroll;
  final foot = top + plan.viewHeight - EndMetrics.lip - EndMetrics.clear;
  return [
    for (final c in plan.cards)
      if (c.hanged && !c.pickedByHunter)
        if (_firstTag(c)?.rect case final r?)
          if (r.top < top ||
              foot - r.top < r.height * EndMetrics.tagShows - 0.01)
            '${c.name}, ${(foot - r.top).toStringAsFixed(1)} px of '
                '${r.height.round()}',
  ];
}

/// Where the window [plan] opens on begins and ends, down to the foot's lip.
(double, double) _window(EndBoardPlan plan) =>
    (plan.initialScroll, plan.initialScroll + plan.viewHeight - EndMetrics.lip);

/// The ends of the board, roof and foot, that hide a card and show no edge of
/// one: none cut there with [EndMetrics.cutLeast] of it out of view, or it looks
/// whole, and as much in view. [at]: were it scrolled there; null: as [plan]
/// opens.
List<String> bareEnds(EndBoardPlan plan, {double? at}) {
  const least = EndMetrics.cutLeast - 0.01;
  final top = at ?? plan.initialScroll;
  final foot = top + plan.viewHeight - EndMetrics.lip;
  final above = plan.cards.where((c) => c.leaned.top <= top - least);
  final below = plan.cards.where((c) => c.leaned.bottom >= foot + least);
  return [
    if (above.isNotEmpty && above.every((c) => c.leaned.bottom < top + least))
      'roof',
    if (below.isNotEmpty && below.every((c) => c.leaned.top > foot - least))
      'foot',
  ];
}

/// The strands of votes that run past the roof or the foot and show no tag cut
/// there, [EndMetrics.tagShows] of it in view and as much out of view: a clean
/// end, as if there were no more. A strand whose card the foot cuts or hides
/// says so by its card, and one wholly above the roof says nothing. [at]: as in
/// [bareEnds].
List<String> bareStrands(EndBoardPlan plan, {double? at}) {
  final top = at ?? plan.initialScroll;
  final foot = top + plan.viewHeight - EndMetrics.lip;
  double least(Rect r) => r.height * EndMetrics.tagShows - 0.01;
  bool above(Rect r) => r.top <= top - least(r);
  bool below(Rect r) => r.bottom >= foot + least(r);
  return [
    for (final c in plan.cards)
      if (c.tags.map((t) => t.rect) case final tags) ...[
        if (tags.any(above) &&
            !tags.every(above) &&
            !tags.any((r) => above(r) && r.bottom >= top + least(r)))
          '${c.name}, roof',
        if (tags.any(below) &&
            c.leaned.bottom < foot + EndMetrics.cutLeast - 0.01 &&
            !tags.any((r) => below(r) && r.top <= foot - least(r)))
          '${c.name}, foot',
      ],
  ];
}

/// How much [plan] hides at its ends and does not say so: any one of
/// [bareEnds] counts for more than all [bareStrands]. [at]: as in [bareEnds].
int unsaid(EndBoardPlan plan, {double? at}) =>
    bareEnds(plan, at: at).length * (2 * plan.cards.length + 1) +
    bareStrands(plan, at: at).length;

/// The cards not whole as [plan] opens (the name, the picture, the role).
List<String> cardsOutOfView(EndBoardPlan plan) {
  final (top, foot) = _window(plan);
  return [
    for (final c in plan.cards)
      if (c.leaned.top < top || c.leaned.bottom > foot) c.name,
  ];
}

List<String> votesOutOfView(EndBoardPlan plan) {
  final (top, foot) = _window(plan);
  return [
    for (final c in plan.cards)
      for (final t in c.tags)
        if (t.rect.top < top || t.rect.bottom > foot) '${t.name} for ${c.name}',
  ];
}
