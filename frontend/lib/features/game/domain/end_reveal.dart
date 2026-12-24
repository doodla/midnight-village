import 'dart:math' as math;
import 'dart:ui';

import '../../../design_system/layout/space.dart' show Motion;
import '../../../design_system/models/role.dart';
import 'end_board_cards.dart';
import 'end_board_metrics.dart';

// The reveal of the end board (docs/specs/frontend/end-board.md, section 8),
// as a timeline: from the board's plan to named beats, each with its start and
// its length, all from the motion tokens. Pure: the board's widgets read one
// clock and ask this where each piece is. Nothing here waits; the whole of it
// is skipped by a tap.
//
// The cards never change places: from the first frame each card lies face
// down in the slot the plan gives it (the board already scrolled where the
// settled board opens), every back with one portrait size ([EndReveal.backs]),
// and only the dead move, out of their slots and back. Nothing is ever drawn
// smaller than it is: a back grows into its face.
//
// No friend's role or team is told before that friend's own card is face up:
// the banner (it says who won), the lantern's pool, the winners' sizes and
// the tags all wait for the faces they would give away.

/// What moves in a beat.
enum RevealBeat {
  /// Nothing moves: the face-down board is read.
  hold,

  /// The board dims while the dead are up ...
  dim,

  /// ... and comes back as they go home.
  undim,

  /// A dead card leaves its slot for the window, big and face down.
  lift,

  /// HANGED slams onto its back; a knock as it lands.
  stamp,

  /// A card turns face up where it is.
  turn,

  /// The cards already up move over for the friend the Hunter took.
  aside,

  /// HANGED lifts off its card, which is about to move.
  unstamp,

  /// The furled banner unrolls, once, its sentence whole.
  banner,

  /// A dead card goes home to its slot.
  drop,

  /// The black ribbon is pinned on the hanged.
  ribbon,

  /// The three middle cards turn (with the last row).
  middle,

  /// The Hunter's twine and slip, once the one he took is back in its slot.
  pick,

  /// The winners grow to their size; the dealt cards come out behind.
  grow,

  /// The lantern's pool comes on.
  pool,

  /// The tags arrive on their twine.
  tags,
}

/// One beat: [kind] from [start] for [length]; about one card ([card]) or one
/// row ([row]) when it says so.
class RevealSpan {
  const RevealSpan(this.kind, this.start, this.length, {this.card, this.row});

  final RevealBeat kind;
  final Duration start;
  final Duration length;
  final int? card;
  final int? row;

  Duration get end => start + length;

  /// How far along it is at [t]: 0 before, 1 after, linear between.
  double at(Duration t) {
    if (t <= start) return 0;
    if (t >= end || length == Duration.zero) return 1;
    return (t - start).inMicroseconds / length.inMicroseconds;
  }

  @override
  String toString() =>
      '${kind.name}${card == null ? '' : ' #$card'}'
      '${row == null ? '' : ' row $row'} '
      '${start.inMilliseconds}+${length.inMilliseconds}';
}

/// The sizes the reveal adds to the board's: how big a dead card is up in the
/// window, and how it is turned there.
abstract final class RevealMetrics {
  /// A dead card up is at most this share of the board's width (the mock's) ...
  static const bigWidthShare = 0.58;

  /// ... clear of the window's edges by this, and of the next card up ...
  static const bigMargin = 12.0;
  static const bigApart = 12.0;

  /// ... with this much under it, for what of HANGED hangs below its edge.
  static const stampRoom = 20.0;

  /// How far a dead card is turned at its biggest (the first one way, the
  /// next the other).
  static const bigTiltDegrees = 3.0;
}

/// One still picture of the reveal, for a phone with motion switched off:
/// from [from] the board is drawn as the timeline has it at [stands].
class RevealStill {
  const RevealStill(this.from, this.stands);

  final Duration from;
  final Duration stands;
}

/// The whole reveal of one board.
class EndReveal {
  const EndReveal({
    required this.spans,
    required this.total,
    required this.knocks,
    required this.thud,
    required this.scroll,
    required this.dead,
    required this.up,
    required this.big,
    required this.bigTurn,
    required this.stills,
    required this.backs,
    required this.backPortrait,
  });

  final List<RevealSpan> spans;

  /// When the last beat ends: the board is settled.
  final Duration total;

  /// The reveal's vibrations: one as each HANGED lands ([thud]), or one light
  /// one as the banner unrolls when nobody is hanged.
  final List<Duration> knocks;
  final bool thud;

  /// Where the board stands scrolled from the first frame to the last: where
  /// the settled board opens ([EndBoardPlan.initialScroll]), the dead in view.
  final double scroll;

  /// The dead, in the order their beats come (the vote's, then the Hunter's
  /// picks), by player id.
  final List<int> dead;

  /// A dead card's twin in its slot: the card with its art filling it (as
  /// wide as the card, the portrait as wide as the paper lets it), centred
  /// on the card. Board coordinates, untilted. By player id.
  final Map<int, Rect> up;

  /// Where each dead card's twin stands while it is up ([up] grown): where it
  /// lifts to, then where each [RevealBeat.aside] of it takes it; and how far
  /// it is turned there (radians). By player id.
  final Map<int, List<Rect>> big;
  final Map<int, double> bigTurn;

  /// The reveal in still pictures, in order, the first from the start: the
  /// same news at the same moments with nothing moving.
  final List<RevealStill> stills;

  /// Every card's back as it lies face down: one portrait size for all, as
  /// wide as its name needs, centred on the card. By player id.
  final Map<int, Rect> backs;
  final double backPortrait;

  /// The beats of [kind] (about [card] or [row] when given).
  Iterable<RevealSpan> all(RevealBeat kind, {int? card, int? row}) =>
      spans.where(
        (s) =>
            s.kind == kind &&
            (card == null || s.card == card) &&
            (row == null || s.row == row),
      );

  /// The one beat of [kind], or null when there is none.
  RevealSpan? of(RevealBeat kind, {int? card, int? row}) =>
      all(kind, card: card, row: row).firstOrNull;

  /// How far [kind] is at [t] (1 when there is no such beat: it is done).
  double at(RevealBeat kind, Duration t, {int? card, int? row}) =>
      of(kind, card: card, row: row)?.at(t) ?? 1;

  /// The turn of the card [id].
  RevealSpan turnOf(int id) => of(RevealBeat.turn, card: id)!;

  bool get anyHanged => dead.isNotEmpty;

  /// Where the timeline stands at [t] when nothing may move: at the last of
  /// [stills] begun.
  Duration stillAt(Duration t) =>
      stills.lastWhere((s) => s.from <= t, orElse: () => stills.first).stands;

  /// Where the dead card [id] stands big at [t], between its places.
  Rect bigAt(int id, Duration t) {
    final places = big[id]!;
    var at = places.first;
    for (final (i, move) in all(RevealBeat.aside, card: id).indexed) {
      at = Rect.lerp(at, places[i + 1], Motion.curve.transform(move.at(t)))!;
    }
    return at;
  }

  /// Whether the dead card [id] is out of its slot at [t] (its twin is
  /// drawn): from its lift to the end of its drop.
  bool isUp(int id, Duration t) {
    final lift = of(RevealBeat.lift, card: id);
    final drop = of(RevealBeat.drop, card: id);
    return lift != null && drop != null && t >= lift.start && t < drop.end;
  }
}

/// The reveal of [plan].
EndReveal revealOf(EndBoardPlan plan) {
  final spans = <RevealSpan>[
    const RevealSpan(RevealBeat.hold, Duration.zero, Motion.newsFrom),
  ];
  final knocks = <Duration>[];
  final stills = [const RevealStill(Duration.zero, Duration.zero)];
  final waves = _wavesOf(plan);
  final dead = [for (final wave in waves) ...wave];

  final (:othersFrom, :homeAt) = waves.isEmpty
      ? _nobody(spans, knocks, stills)
      : _deaths(waves, spans, knocks, stills);
  final turned = _others(plan, spans, othersFrom, nobody: dead.isEmpty);

  // Only now does everything lie face up: what tells who won may come.
  final allUp = homeAt > turned ? homeAt : turned;
  for (final kind in [RevealBeat.grow, RevealBeat.pool, RevealBeat.tags]) {
    spans.add(RevealSpan(kind, allUp, Motion.settle));
  }
  final total = _latest([for (final s in spans) s.end]);
  stills.add(RevealStill(allUp, total));

  final scroll = plan.scrolls ? plan.initialScroll : 0.0;
  final backPortrait = plan.cards
      .map((c) => c.portraitWidth)
      .fold(double.infinity, math.min);
  final up = {for (final c in dead) c.id: upOf(c)};
  final turns = {
    for (final (i, c) in dead.indexed)
      c.id: (i.isEven ? -1 : 1) * RevealMetrics.bigTiltDegrees * math.pi / 180,
  };
  return EndReveal(
    spans: spans,
    total: total,
    knocks: knocks,
    thud: dead.isNotEmpty,
    scroll: scroll,
    dead: [for (final c in dead) c.id],
    up: up,
    big: _bigOf(plan, waves, up, scroll),
    bigTurn: turns,
    stills: stills,
    backs: {for (final c in plan.cards) c.id: backOf(c, backPortrait)},
    backPortrait: backPortrait,
  );
}

/// The dead in the order their cards come up: those the vote hanged, together;
/// then whoever the Hunters among them took, together; then whoever a Hunter
/// among those took. A card never comes up before the Hunter who took it is
/// face up.
List<List<EndCard>> _wavesOf(EndBoardPlan plan) {
  var wave = [
    for (final c in plan.cards)
      if (c.hanged && !c.pickedByHunter) c,
  ];
  final waves = <List<EndCard>>[];
  final left = [
    for (final c in plan.cards)
      if (c.hanged && c.pickedByHunter) c,
  ];
  while (wave.isNotEmpty) {
    waves.add(wave);
    final hunters = {for (final c in wave) c.id};
    final took = {
      for (final p in plan.picks)
        if (hunters.contains(p.hunterId)) p.pickId,
    };
    wave = [
      for (final c in left)
        if (took.contains(c.id)) c,
    ];
    left.removeWhere(wave.contains);
  }
  if (left.isNotEmpty) waves.add(left);
  return waves;
}

typedef _Turning = ({Duration othersFrom, Duration homeAt});

/// The deaths: up big and face down, HANGED on the back, the turn, and the
/// banner once the last of them is face up; then all of them home together.
_Turning _deaths(
  List<List<EndCard>> waves,
  List<RevealSpan> spans,
  List<Duration> knocks,
  List<RevealStill> stills,
) {
  const from = Motion.newsFrom;
  spans.add(const RevealSpan(RevealBeat.dim, from, Motion.quick));
  var start = from;
  var faceUp = from;
  for (final (w, wave) in waves.indexed) {
    // One short stagger for the wave, however many it is.
    final apart = Motion.press * (1 / math.max(1, wave.length - 1));
    void each(RevealBeat kind, Duration at, Duration length) {
      for (final (i, c) in wave.indexed) {
        spans.add(RevealSpan(kind, at + apart * i, length, card: c.id));
      }
    }

    final last = apart * (wave.length - 1);
    final Duration turnFrom;
    if (w == 0) {
      each(RevealBeat.lift, start, Motion.settle);
      const lands = Motion.hangedLands;
      each(RevealBeat.stamp, start + lands - Motion.press, Motion.press);
      knocks.addAll([
        for (var i = 0; i < wave.length; i++) start + lands + apart * i,
      ]);
      turnFrom = start + lands + last;
      stills.add(RevealStill(start + lands, turnFrom));
    } else {
      // Those already up move over, and the friend taken comes up beside.
      for (final c in waves.take(w).expand((wave) => wave)) {
        spans.add(
          RevealSpan(RevealBeat.aside, start, Motion.settle, card: c.id),
        );
      }
      each(RevealBeat.lift, start + Motion.press, Motion.settle);
      turnFrom = start + Motion.press + Motion.settle + last;
      stills.add(RevealStill(turnFrom, turnFrom));
    }
    each(RevealBeat.turn, turnFrom, Motion.settle);
    faceUp = turnFrom + last + Motion.settle;
    final next = start + (w == 0 ? Motion.hangedHeld : Motion.takenHeld);
    if (w + 1 < waves.length) {
      stills.add(RevealStill(faceUp, faceUp));
      start = w == 0 ? start + Motion.takenFrom : next;
    } else {
      start = next;
    }
  }
  final banner = RevealSpan(RevealBeat.banner, faceUp, Motion.bannerOpens);
  spans.add(banner);
  stills.add(RevealStill(banner.start, banner.end));
  final home = start > banner.end ? start : banner.end;
  for (final (w, wave) in waves.indexed) {
    for (final c in wave) {
      final drop = RevealSpan(RevealBeat.drop, home, Motion.settle, card: c.id);
      spans
        ..add(drop)
        ..add(
          RevealSpan(RevealBeat.ribbon, drop.end, Motion.press, card: c.id),
        );
      if (w == 0) {
        final off = waves.length > 1
            ? Motion.newsFrom + Motion.takenFrom
            : drop.start;
        spans.add(
          RevealSpan(RevealBeat.unstamp, off, Motion.quick, card: c.id),
        );
      }
      if (c.pickedByHunter) {
        spans.add(
          RevealSpan(RevealBeat.pick, drop.end, Motion.settle, card: c.id),
        );
      }
    }
  }
  spans.add(RevealSpan(RevealBeat.undim, home, Motion.settle));
  return (
    othersFrom: home + Motion.othersAfter,
    homeAt: home + Motion.settle + Motion.press,
  );
}

/// Nobody hanged: the banner's news first, with the light knock.
_Turning _nobody(
  List<RevealSpan> spans,
  List<Duration> knocks,
  List<RevealStill> stills,
) {
  const banner = RevealSpan(
    RevealBeat.banner,
    Motion.newsFrom,
    Motion.bannerOpens,
  );
  spans.add(banner);
  knocks.add(banner.start);
  stills.add(RevealStill(banner.start, banner.end));
  return (othersFrom: banner.start + Motion.nobodyTurns, homeAt: Duration.zero);
}

/// Row by row from [from], every card still face down turns where it lies,
/// the middle cards with the last row; with [nobody] hanged the Werewolves
/// after all the others. Gives when the last of them is face up.
Duration _others(
  EndBoardPlan plan,
  List<RevealSpan> spans,
  Duration from, {
  required bool nobody,
}) {
  final rows = [
    for (final (r, row) in plan.rows.indexed)
      (
        r,
        [
          for (final i in row)
            if (!plan.cards[i].hanged) plan.cards[i],
        ],
      ),
  ];
  bool waits(EndCard c) => nobody && !c.noOne && c.face == RoleId.werewolf;
  final turning = [
    for (final (r, row) in rows)
      if (row.any((c) => !waits(c)))
        (
          r,
          [
            for (final c in row)
              if (!waits(c)) c,
          ],
        ),
  ];
  // A tall board (long names, a row each) closes its rows up: the cascade is
  // never longer than five rows' worth.
  final apart = turning.length <= _cascadeRows
      ? Motion.othersRow
      : Motion.othersRow * ((_cascadeRows - 1) / (turning.length - 1));
  void turn(EndCard c, int row, Duration at) => spans.add(
    RevealSpan(RevealBeat.turn, at, Motion.settle, card: c.id, row: row),
  );
  var last = from;
  for (final (k, (r, row)) in turning.indexed) {
    last = from + apart * k;
    for (final c in row) {
      turn(c, r, last);
    }
  }
  spans.add(RevealSpan(RevealBeat.middle, last, Motion.settle));
  final wolves = [
    for (final (r, row) in rows)
      for (final c in row)
        if (waits(c)) (r, c),
  ];
  if (wolves.isNotEmpty) last += Motion.quick;
  for (final (r, c) in wolves) {
    turn(c, r, last);
  }
  return last + Motion.settle;
}

/// The back of [c] face down, with a portrait [portrait] wide: as wide as the
/// portrait and its paper, or the name and its room, centred on the card.
/// Never wider or taller than the card.
Rect backOf(EndCard c, double portrait) {
  final width = math.min(
    c.rect.width,
    math.max(portrait + 2 * EndMetrics.portraitInset, c.nameWidth),
  );
  final height = math.min(
    c.rect.height,
    EndMetrics.cardHeight(portrait, header: c.header),
  );
  return Rect.fromCenter(center: c.rect.center, width: width, height: height);
}

/// A dead card's twin in its slot: as wide as the card, its portrait as wide
/// as the paper lets it, so the art fills the card.
Rect upOf(EndCard c) => Rect.fromCenter(
  center: c.rect.center,
  width: c.rect.width,
  height: EndMetrics.cardHeight(
    c.rect.width - 2 * EndMetrics.portraitInset,
    header: c.header,
  ),
);

/// The most rows the cascade of turns gives a full [Motion.othersRow] each.
const _cascadeRows = 5;

Duration _latest(Iterable<Duration> times) =>
    times.fold(Duration.zero, (a, b) => b > a ? b : a);

/// Where each dead card stands while it is up: all that are up in a wave
/// share the window ([_share]), so a card has a place for each wave it is up
/// in.
Map<int, List<Rect>> _bigOf(
  EndBoardPlan plan,
  List<List<EndCard>> waves,
  Map<int, Rect> up,
  double scroll,
) {
  final room = Rect.fromLTWH(
    0,
    scroll,
    plan.boardWidth,
    plan.seenAtTop,
  ).deflate(RevealMetrics.bigMargin);
  final widest = RevealMetrics.bigWidthShare * plan.boardWidth;
  final places = <int, List<Rect>>{};
  final standing = <int>[];
  for (final wave in waves) {
    standing.addAll([for (final c in wave) c.id]);
    final at = _share(room, [for (final id in standing) up[id]!.size], widest);
    for (final (i, id) in standing.indexed) {
      places.putIfAbsent(id, () => []).add(at[i]);
    }
  }
  return places;
}

/// [cards] (their sizes in their slots) sharing [room] as large as they go:
/// side by side or stacked, whichever leaves them larger, all of one width,
/// none wider than [widest] and none smaller than it is. Each is whole in its
/// own share of the room, turned and with [RevealMetrics.stampRoom] under it.
List<Rect> _share(Rect room, List<Size> cards, double widest) {
  const turn = RevealMetrics.bigTiltDegrees * math.pi / 180;
  const gap = RevealMetrics.bigApart;
  final n = cards.length;
  Size cellOf(int columns) {
    final rows = (n / columns).ceil();
    return Size(
      (room.width - gap * (columns - 1)) / columns,
      (room.height - gap * (rows - 1)) / rows,
    );
  }

  double widthIn(Size cell) => cards.fold(widest, (least, c) {
    final tall = c.height / c.width;
    return [
      least,
      cell.width / (math.cos(turn) + tall * math.sin(turn)),
      (cell.height - RevealMetrics.stampRoom) /
          (math.sin(turn) + tall * math.cos(turn)),
    ].reduce(math.min);
  });
  var columns = 1;
  for (var k = 2; k <= n; k++) {
    if (widthIn(cellOf(k)) > widthIn(cellOf(columns))) columns = k;
  }
  final cell = cellOf(columns);
  final width = widthIn(cell);
  return [
    for (final (i, c) in cards.indexed)
      () {
        final row = i ~/ columns;
        final inRow = math.min(columns, n - row * columns);
        final along = i % columns - (inRow - 1) / 2;
        final w = math.max(c.width, width);
        return Rect.fromCenter(
          center: Offset(
            room.center.dx + along * (cell.width + gap),
            room.top +
                row * (cell.height + gap) +
                (cell.height - RevealMetrics.stampRoom) / 2,
          ),
          width: w,
          height: w * c.height / c.width,
        );
      }(),
  ];
}
