import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/features/game/domain/end_board.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';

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
/// scrolls and can show every player's name with the hanged's cards and the top
/// of their votes does: with the most of the votes whole that any such opening
/// has, then the most cards, then the clear air at the edges, and as high as
/// that allows. An end that hides a card shows the edge of one ([bareEnds]),
/// then a strand that runs past an end shows a tag cut there ([bareStrands]),
/// whatever votes that costs, wherever no name in view and no hanged card is
/// lost for it. Else it shows whole, above the foot's lip, the most of this
/// list that some opening can: the hanged with what hangs on them, the living
/// Werewolves and your card; the same without your card; with fewer of the
/// Werewolves (those nearest the hanged stay) and your card, then without it;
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
  expect(wholeNames(top), isTrue, reason: '$name: an edge cuts a name');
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
  if (hanged.isEmpty) {
    expect(top, lessThanOrEqualTo(first), reason: name);
    for (final s in [for (var s = 0.0; s < first; s += 0.25) s, first]) {
      expect(
        s > most || !wholeNames(s) || unsaid(plan, at: s) >= bare,
        isTrue,
        reason: '$name: at $s more ends say they hide something than at $top',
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
    for (final c in plan.cards)
      if (!c.noOne) c.nameRect,
  ];
  // How many of [boxes] are whole in the window at scroll [s].
  int whole(double s, Iterable<Rect> boxes, {double slack = 0}) => boxes
      .where((r) => r.top >= s - slack && r.bottom <= s + seen + slack)
      .length;
  final votes = [for (final c in hanged) ...c.tags.map((t) => t.rect)];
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
  final told = whole(top, votes, slack: 0.02);
  if (open.isNotEmpty) {
    expect(
      whole(top, everyName, slack: 0.02),
      everyName.length,
      reason: '$name: it could show every name, and does not (at $top)',
    );
    final shown = whole(top, all, slack: 0.02);
    for (final s in open) {
      final (t, c) = (whole(s, votes), whole(s, all));
      final bareThere = unsaid(plan, at: s);
      expect(
        bareThere,
        greaterThanOrEqualTo(bare),
        reason: '$name: at $s more ends say they hide something than at $top',
      );
      if (bareThere > bare) continue;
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
  // No opening that still shows all of these leaves less unsaid at its ends,
  // nor as little with a vote more.
  final kept = [
    for (final r in everyName)
      if (whole(top, [r], slack: 0.02) == 1) r,
  ];
  for (final s in [for (var s = 0.0; s < most; s += 0.25) s, most]) {
    if (!wholeNames(s) || whole(s, kept) < kept.length) continue;
    final bareThere = unsaid(plan, at: s);
    expect(
      bareThere > bare || bareThere == bare && whole(s, votes) <= told,
      isTrue,
      reason:
          '$name: at $s it shows ${whole(s, votes)} votes and leaves '
          '$bareThere unsaid, and it opens at $top with $told and $bare',
    );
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
    final ways = showing(boxes, uncut: !withCut);
    if (ways.isEmpty || !withCut && !uncut) continue;
    // A way to show it whole is worse where it hides a name in view here, else
    // leaves more unsaid at the ends, else shows fewer votes.
    bool worse(double s) {
      final there = unsaid(plan, at: s);
      return whole(s, kept) < kept.length ||
          there > bare ||
          there == bare && whole(s, votes, slack: 0.02) < told;
    }

    // To say more at an end it need not be whole; there whole cards come before
    // the air. To a vote more only the air and the eave's cut give way.
    final says = ways.any((s) => unsaid(plan, at: s) > bare);
    if (says && ways.every(worse)) return;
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
        whole(s, kept) == kept.length &&
        whole(s, votes) >= told,
  );
  expect(
    cut || !cutToo,
    isTrue,
    reason: '$name: opened with no card cut by the eave',
  );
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

List<String> namesCut(EndBoardPlan plan) {
  final (top, foot) = _window(plan);
  bool across(Rect name, double edge) =>
      name.top < edge - 0.02 && name.bottom > edge + 0.02;
  return [
    for (final c in plan.cards)
      if (across(c.nameSet, top) || across(c.nameSet, foot)) c.name,
  ];
}
