import 'dart:math' as math;
import 'dart:ui';

import '../../../design_system/models/role.dart';
import 'end_board_cards.dart';
import 'end_board_metrics.dart';
import 'end_night_view.dart';
import 'end_story.dart';
import 'night_timeline.dart';

// What happened (docs/specs/frontend/end-board.md, section 8): where the
// middle cards a step is about lie for it, and where the board stands. A
// middle card is lifted onto the board beside the one who acted, so no thread
// leaves the board, and only where it covers nothing: friends read a card
// lying on another player's as that player's. Pure: from the plan alone.

/// How a step is laid: where the board stands ([scroll]), the players' cards
/// lifted from their seats ([docked], [nightViewOf]), the middle cards on the
/// board ([lifted], in the board's frame), how far the rows under the one who
/// acted are slid down for them ([slid], [gap]), and whether they stay in the
/// foot instead ([inFoot]).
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

/// How [step], about the cards of [players], is laid. Its middle cards are
/// lifted clear of every card, seal and the lantern, in the window with the
/// one who acted. The board stands where [nightViewOf] has it, or is scrolled
/// as little as shows them both. Where the cards lie too close, the rows under
/// the one who acted slide down and leave the room, and the board is longer by
/// as much. Where the window is too low even for that, the cards stay in the
/// foot, and the board stands low, so the thread down to them is short.
NightLay nightLayOf(
  EndBoardPlan plan,
  StoryStep? step,
  List<int> players, {
  bool deal = false,
}) {
  NightLay lay(
    ({double scroll, Map<int, Offset> docked}) view, {
    _Lift? lift,
    bool inFoot = false,
  }) => (
    scroll: lift?.scroll ?? view.scroll,
    docked: view.docked,
    slid: lift?.slid ?? const {},
    gap: lift?.gap ?? 0,
    lifted: lift?.lifted ?? const {},
    inFoot: inFoot,
  );
  if (deal || !_aboutMiddles(step)) {
    return lay(nightViewOf(plan, players, deal: deal));
  }
  return (_found[plan] ??= Map.identity()).putIfAbsent(step!, () {
    final view = nightViewOf(plan, players);
    final roomy = _rooms.first, close = _rooms.last;
    final (:slid, :gap) = _slideFor(plan, step, players, view.docked);
    final lift =
        _liftOf(plan, step, view, rooms: roomy) ??
        _liftOf(plan, step, view, rooms: roomy, slid: slid, gap: gap) ??
        _liftOf(plan, step, view, rooms: close) ??
        _liftOf(plan, step, view, rooms: close, slid: slid, gap: gap);
    return lift != null
        ? lay(view, lift: lift)
        : lay(nightLowView(plan, players), inFoot: true);
  });
}

/// How much longer than its cards need the board is all night: the most any
/// step of [story] slides its rows down. One length, so no step moves the
/// board's foot.
double nightGapOf(EndBoardPlan plan, EndStory? story) {
  if (story == null) return 0;
  // Asked at every step by all that lies on the board: worked out once.
  final known = _gaps[plan];
  if (known != null && identical(known.story, story)) return known.gap;
  final gap = [
    for (final step in story.steps)
      nightLayOf(plan, step, [
        for (final p in step.places)
          if (p is PlayerPlace) p.playerId,
      ]).gap,
  ].fold(0.0, math.max);
  _gaps[plan] = (story: story, gap: gap);
  return gap;
}

final _gaps = Expando<({EndStory story, double gap})>();

/// Middle cards lifted onto the board, and what makes way for them.
typedef _Lift = ({
  double scroll,
  Map<int, Offset> slid,
  double gap,
  Map<int, Rect> lifted,
});

/// How far the cards under the row of the one who acted slide down so a
/// middle card has room between: [gap], and each card's own ([slid]).
({Map<int, Offset> slid, double gap}) _slideFor(
  EndBoardPlan plan,
  StoryStep step,
  List<int> players,
  Map<int, Offset> docked,
) {
  final actor = plan.card(step.actors.first);
  final near = actor.leaned.shift(docked[actor.id] ?? Offset.zero);
  bool under(EndCard c) =>
      !players.contains(c.id) && c.leaned.center.dy > near.bottom;
  // The foot of the actor's row: of every card beside it.
  final row = [
    near.bottom,
    for (final c in plan.cards)
      if (!under(c) && c.leaned.center.dy > near.top) ...[
        c.leaned.bottom,
        ?c.sealRect?.bottom,
      ],
  ].reduce(math.max);
  final (:size, :rise) = _sizesOf(plan, step, actor).first;
  final pair = step.places.whereType<CenterPlace>().length > 1;
  final room =
      _rooms.first.first +
      size.height +
      (pair ? rise : 0) +
      2 * EndMetrics.clear;
  final next = [
    for (final c in plan.cards)
      if (under(c)) c.leaned.top,
  ].fold(plan.boardHeight - EndMetrics.lip, math.min);
  final gap = math.max(0.0, row + room - next);
  return (
    slid: {
      for (final c in plan.cards)
        if (under(c)) c.id: Offset(0, gap),
    },
    gap: gap,
  );
}

/// Whether [step] is about a middle card, and someone acted for it.
bool _aboutMiddles(StoryStep? step) =>
    step != null &&
    step.actors.isNotEmpty &&
    step.places.any((p) => p is CenterPlace);

/// How much of the back card of a fanned pair shows past the front one,
/// across: its strip all, and this share of its face.
const _fanShows = 2 / 3;

/// The air between the one who acted and a lifted card: room for the thread
/// and its two ends, less where that finds no place, and only when no size,
/// no scroll and no sliding of the rows does, the least.
const _rooms = [
  [EndMetrics.clear * 6, EndMetrics.clear * 3],
  [EndMetrics.clear],
];

/// The middle cards of [step] on the board and where it stands for them,
/// from where it would stand without them ([view]), the rows under the one who
/// acted slid down by [gap] ([slid]); null where there is no clear place for
/// them all.
_Lift? _liftOf(
  EndBoardPlan plan,
  StoryStep step,
  ({double scroll, Map<int, Offset> docked}) view, {
  required List<double> rooms,
  Map<int, Offset> slid = const {},
  double gap = 0,
}) {
  final middles = [
    for (final p in step.places)
      if (p is CenterPlace) p.index,
  ];
  final docked = {...slid, ...view.docked};
  final scroll = view.scroll;
  final actor = plan.card(step.actors.first);
  Rect lying(Rect r, int id) => r.shift(docked[id] ?? Offset.zero);
  final near = lying(actor.leaned, actor.id);
  final taken = [
    plan.lantern,
    for (final c in plan.cards) ...[
      lying(c.leaned, c.id),
      if (c.sealRect case final seal?) lying(seal, c.id),
    ],
  ];
  // What must be in the window together: the one who acted, with the seal,
  // then each card as it is placed.
  final own = [
    near,
    if (actor.sealRect case final seal?) lying(seal, actor.id),
  ];
  for (final (:size, :rise) in _sizesOf(plan, step, actor)) {
    for (final still in [true, if (plan.scrolls || gap > 0) false]) {
      Rect? place(Size size, List<Rect> placed) => nightClearAt(
        actor: near,
        size: size,
        taken: [...taken, ...placed],
        window: _windowFor(
          plan,
          [...own, ...placed],
          scroll: still ? scroll : null,
          gap: gap,
        ),
        rooms: rooms,
      );
      final apart = <Rect>[];
      for (final _ in middles) {
        final at = place(size, apart);
        if (at == null) break;
        apart.add(at);
      }
      var lifted = {
        if (apart.length == middles.length)
          for (final (k, i) in middles.indexed) i: apart[k],
      };
      // Fanned: the second lies over the first's far side, raised by the
      // first's strip, so its strip and the most of its face show.
      if (lifted.isEmpty && middles.length == 2) {
        final across = size.width * _fanShows;
        final pair = Size(across + size.width, size.height + rise);
        if (place(pair, const []) case final at?) {
          lifted = {
            middles.first: at.topLeft + Offset(0, rise) & size,
            middles.last: at.topLeft + Offset(across, 0) & size,
          };
        }
      }
      if (lifted.isEmpty) continue;
      final (least, most) = _scrollsFor(plan, [
        ...own,
        ...lifted.values,
      ], gap: gap);
      return (
        scroll: math.max(least, math.min(most, scroll)),
        slid: slid,
        gap: gap,
        lifted: lifted,
      );
    }
  }
  return null;
}

/// The sizes a middle card may be lifted at, the first best: as wide as the
/// board's cards, as its own words and portrait need, then with the portrait
/// of a loser's card. Never smaller: its words are set at one size in all.
/// [rise]: how far its strip reaches up from its foot.
List<({Size size, double rise})> _sizesOf(
  EndBoardPlan plan,
  StoryStep step,
  EndCard actor,
) {
  final shown = <RoleId>{
    for (final p in step.places)
      if (p is CenterPlace) step.after.centre[p.index].strip,
    // The card a take put in the taker's hands lay there before it.
    ?step.after.players[actor.id]?.strip,
  };
  final words =
      shown.map((r) => plan.roleWords[r] ?? 0).fold(0.0, math.max) +
      EndMetrics.roleRoom;
  final rise = 2 * EndMetrics.stripUp + actor.stripHeight;
  final pw = actor.portraitWidth;
  ({Size size, double rise}) at(double portrait, double width) => (
    size: Size(width, EndMetrics.cardHeight(portrait, header: 0)),
    rise: rise,
  );
  double snug(double portrait) =>
      math.max(words, portrait + 2 * EndMetrics.portraitInset);
  final widest = plan.cards.map((c) => c.rect.width).fold(0.0, math.max);
  final small = math.min(pw, EndMetrics.loserPortrait);
  return [
    at(pw, math.max(widest, snug(pw))),
    at(pw, snug(pw)),
    if (small < pw) at(small, snug(small)),
  ];
}

/// The portrait's width on a middle card lifted at [size]: the actor's
/// ([portraitWidth]), or as much smaller as the card is lower.
double nightLiftedPortrait(Size size, double portraitWidth) => math.min(
  portraitWidth,
  (size.height - EndMetrics.cardFoot) / EndMetrics.portraitHeight(1),
);

/// The scrolls at which [together] is whole in the window, a little clear of
/// its edges, on a board made longer by [gap].
(double, double) _scrollsFor(
  EndBoardPlan plan,
  List<Rect> together, {
  required double gap,
}) {
  const air = EndMetrics.clear;
  final seen = plan.viewHeight - EndMetrics.lip;
  final top = together.map((r) => r.top).reduce(math.min);
  final bottom = together.map((r) => r.bottom).reduce(math.max);
  final most = (plan.scrolls ? nightMostScroll(plan) : 0.0) + gap;
  return (
    math.max(0, bottom + air - seen),
    math.max(0, math.min(most, top - air)),
  );
}

/// Where on the board another card may lie and be in the window: the window
/// as it stands at [scroll], or (null) wherever a scroll shows it with
/// [together].
Rect _windowFor(
  EndBoardPlan plan,
  List<Rect> together, {
  required double? scroll,
  required double gap,
}) {
  const air = EndMetrics.clear;
  final seen = plan.viewHeight - EndMetrics.lip;
  final (least, most) = scroll == null
      ? _scrollsFor(plan, together, gap: gap)
      : (scroll, scroll);
  return Rect.fromLTRB(
    air,
    least + air,
    plan.boardWidth - air,
    most + seen - air,
  );
}
