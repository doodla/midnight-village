import 'dart:math' as math;
import 'dart:ui';

import '../../../design_system/models/role.dart';
import 'end_board_cards.dart';
import 'end_board_metrics.dart';
import 'end_night_view.dart';
import 'end_story.dart';
import 'night_timeline.dart';

// What happened (docs/specs/frontend/end-board.md, section 8): where the
// middle cards a step is about lie for it, and where the board stands. One
// place at every table: right under the row of the one who acted, the rows
// below sliding down to make room, so a middle card never lies on a friend's
// (it would be read as that friend's). Pure: from the plan alone.

/// How a step is laid: where the board stands ([scroll]), the players' cards
/// lifted from their seats ([docked], [nightViewOf]), the middle cards on the
/// board ([lifted], in the board's frame), how far the rows under them are
/// slid down ([slid], [gap]), and whether the middle cards stay in the foot
/// instead ([inFoot]).
typedef NightLay = ({
  double scroll,
  Map<int, Offset> docked,
  Map<int, Offset> slid,
  double gap,
  Map<int, Rect> lifted,
  bool inFoot,
});

/// The lays found, kept with their plan: the window, the board and the foot
/// all ask, some of them as they paint.
final _found = Expando<Map<StoryStep, NightLay>>();

/// How [step], about the cards of [players], is laid. Its middle cards lie
/// under the one who acted; the board stands where [nightViewOf] has it, or is
/// scrolled as little as shows them both. Where the window is too low for
/// both, the cards stay in the foot, and the board stands low, so the thread
/// down to them is short.
NightLay nightLayOf(
  EndBoardPlan plan,
  StoryStep? step,
  List<int> players, {
  bool deal = false,
}) {
  NightLay plain(
    ({double scroll, Map<int, Offset> docked}) view, {
    bool inFoot = false,
  }) => (
    scroll: view.scroll,
    docked: view.docked,
    slid: const {},
    gap: 0,
    lifted: const {},
    inFoot: inFoot,
  );
  if (deal || !_aboutMiddles(step)) {
    return plain(nightViewOf(plan, players, deal: deal));
  }
  return (_found[plan] ??= Map.identity()).putIfAbsent(
    step!,
    () =>
        _underActor(plan, step, players) ??
        plain(nightLowView(plan, players), inFoot: true),
  );
}

/// How much longer than its cards need the board is all night: the most any
/// step of [story] slides its rows down. One length, so no step moves the
/// board's foot.
double nightGapOf(EndBoardPlan plan, EndStory? story) => [
  for (final step in story?.steps ?? const <StoryStep>[])
    if (_aboutMiddles(step))
      nightLayOf(plan, step, [
        for (final p in step.places)
          if (p is PlayerPlace) p.playerId,
      ]).gap,
].fold(0, math.max);

/// Whether [step] is about a middle card, and someone acted for it.
bool _aboutMiddles(StoryStep? step) =>
    step != null &&
    step.actors.isNotEmpty &&
    step.places.any((p) => p is CenterPlace);

/// The middle cards of [step] under the row of the one who acted, side by
/// side, with the players' portrait or else the loser's smaller one; null
/// where the window cannot show them with the step's players.
NightLay? _underActor(EndBoardPlan plan, StoryStep step, List<int> players) {
  const air = EndMetrics.clear;
  final view = nightViewOf(plan, players);
  final actor = plan.card(step.actors.first);
  Rect seen(EndCard c) {
    final seal = c.sealRect;
    return seal == null ? c.leaned : c.leaned.expandToInclude(seal);
  }

  final near = seen(actor);
  final under = [
    for (final c in plan.cards)
      if (c.leaned.center.dy > near.bottom) c,
  ];
  // The foot of the actor's row: of every card beside it.
  final row = [
    for (final c in plan.cards)
      if (!under.contains(c) && seen(c).bottom > near.top) seen(c).bottom,
  ].reduce(math.max);
  final next = [
    plan.boardHeight - EndMetrics.lip,
    for (final c in under) seen(c).top,
  ].reduce(math.min);
  final middles = [
    for (final p in step.places)
      if (p is CenterPlace) p.index,
  ];
  for (final portrait in {
    actor.portraitWidth,
    math.min(actor.portraitWidth, EndMetrics.loserPortrait),
  }) {
    final size = _sizeOf(plan, step, actor, portrait, middles.length);
    final wide = size.width * middles.length + air * (middles.length - 1);
    // Inside the frame, as the players' cards are.
    const edge = EndMetrics.insetX;
    if (wide > plan.boardWidth - 2 * edge) continue;
    final left = math.max(
      edge,
      math.min(actor.rect.center.dx - wide / 2, plan.boardWidth - edge - wide),
    );
    // Room for the thread and its two ends, and clear of the lantern.
    final lantern = plan.lantern.inflate(air);
    final top = math.max(
      row + air * 6,
      left + wide > lantern.left ? lantern.bottom : 0.0,
    );
    final gap = math.max(0.0, top + size.height + 2 * air - next);
    final lifted = {
      for (final (k, i) in middles.indexed)
        i: Offset(left + k * (size.width + air), top) & size,
    };
    final slid = {for (final c in under) c.id: Offset(0, gap)};
    final shown = [
      for (final id in players)
        seen(plan.card(id)).shift(slid[id] ?? Offset.zero),
      ...lifted.values,
    ];
    // The scrolls at which all of them are whole in the window.
    final window = plan.viewHeight - EndMetrics.lip;
    final most = (plan.scrolls ? nightMostScroll(plan) : 0.0) + gap;
    final least = math.max(
      0.0,
      shown.map((r) => r.bottom).reduce(math.max) + air - window,
    );
    final last = math.min(most, shown.map((r) => r.top).reduce(math.min) - air);
    if (least > math.max(0, last)) continue;
    return (
      scroll: math.max(least, math.min(math.max(0, last), view.scroll)),
      docked: view.docked,
      slid: slid,
      gap: gap,
      lifted: lifted,
      inFoot: false,
    );
  }
  return null;
}

/// A middle card of [step] with a [portrait] this wide: as wide as the card
/// of the one who acted, no wider than leaves [count] of them room side by
/// side, or else as its own words need.
Size _sizeOf(
  EndBoardPlan plan,
  StoryStep step,
  EndCard actor,
  double portrait,
  int count,
) {
  final strips = <RoleId>{
    for (final p in step.places)
      if (p is CenterPlace) step.after.centre[p.index].strip,
    // The card a take put in the taker's hands lay there before it.
    ?step.after.players[actor.id]?.strip,
  };
  return Size(
    [
      portrait + 2 * EndMetrics.portraitInset,
      math.min(
        actor.rect.width,
        (plan.boardWidth -
                2 * EndMetrics.insetX -
                (count - 1) * EndMetrics.clear) /
            count,
      ),
      for (final r in strips) (plan.roleWords[r] ?? 0) + EndMetrics.roleRoom,
    ].reduce(math.max),
    EndMetrics.cardHeight(portrait, header: 0),
  );
}

/// The portrait's width on a middle card lifted at [size]: the actor's
/// ([portraitWidth]), or as much smaller as the card is lower.
double nightLiftedPortrait(Size size, double portraitWidth) => math.min(
  portraitWidth,
  (size.height - EndMetrics.cardFoot) / EndMetrics.portraitHeight(1),
);
