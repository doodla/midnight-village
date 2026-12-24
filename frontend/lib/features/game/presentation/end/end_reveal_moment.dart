import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/board_pieces.dart';
import '../../../../design_system/primitives/death_mark.dart';
import '../../../../design_system/primitives/drawn.dart';
import '../../../../design_system/primitives/furled_scroll.dart';
import '../../../../design_system/primitives/one_light.dart';
import '../../../../design_system/primitives/paper_flip.dart';
import '../../../../design_system/primitives/paper_light.dart';
import '../../../../design_system/primitives/sliced_art.dart';
import '../../../../design_system/primitives/twine.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_board.dart';
import '../../domain/end_board_metrics.dart';
import '../../domain/end_reveal.dart';
import 'end_reveal.dart';

// The reveal's moment (split from end_reveal.dart): the board dimming, each
// dead card's twin up big and turning in the lantern's light, HANGED landing
// on its back with its rays behind every card, the Hunter's twine, and the
// banner unrolling from its furl, once.

/// The board dims while the dead are up, over the board's frame: still seen,
/// as the mock's is.
class RevealDim extends StatelessWidget {
  const RevealDim({super.key, required this.driver});

  final EndRevealDriver driver;

  /// How dark the board is at its dimmest.
  static const shade = 0.4;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: revealPaint(
      driver,
      opacity: () =>
          driver.at(RevealBeat.dim) * (1 - driver.at(RevealBeat.undim)),
      child: ColoredBox(
        color: context.skin.parts.boardShade.withValues(alpha: shade),
      ),
    ),
  );
}

/// How far a dead card is up: 0 in its slot, 1 big in the middle.
double liftedOf(EndRevealDriver driver, int card) =>
    Motion.curve.transform(driver.at(RevealBeat.lift, card: card)) *
    (1 - Motion.curve.transform(driver.at(RevealBeat.drop, card: card)));

/// Where a dead card is at this moment while it is up: its middle on the
/// board, its width and how far it is turned.
({Offset middle, double width, double turn}) _upAt(
  EndRevealDriver driver,
  EndCard card,
) {
  final reveal = driver.reveal!;
  final box = reveal.up[card.id]!;
  final big = reveal.bigAt(card.id, driver.now);
  final up = liftedOf(driver, card.id);
  // It leaves at its back's size and tilt and lands at the card's own.
  final (width, turn) = driver.at(RevealBeat.drop, card: card.id) > 0
      ? (math.max(box.width, card.rect.width), card.angle)
      : (box.width, backAngleOf(card));
  return (
    middle: Offset.lerp(box.center, big.center, up)!,
    width: lerpDouble(width, big.width, up)!,
    turn: lerpDouble(turn, reveal.bigTurn[card.id]!, up)!,
  );
}

/// What takes a card drawn at [from] to where it is now.
Matrix4 _follow(EndRevealDriver driver, EndCard card, Rect from) {
  final (:middle, :width, :turn) = _upAt(driver, card);
  final by = middle - from.center;
  return Matrix4.translationValues(by.dx, by.dy, 0)..multiply(
    about(
      from.size.center(Offset.zero),
      scaled(width / from.width)..rotateZ(turn),
    ),
  );
}

/// A dead card's twin, drawn over the board while it is up, in a box of
/// [EndReveal.up]: it leaves its slot face down, the very back that lies there,
/// grows to its place up ([EndReveal.bigAt]) and to a tilt of a few degrees,
/// takes HANGED on its back ([RevealStamp]), turns face up in the lantern's
/// warm light, is held, and goes home to its slot, where the card itself
/// stands in the frame it lands. One solid card all the way.
class RevealHanged extends StatelessWidget {
  const RevealHanged({
    super.key,
    required this.driver,
    required this.card,
    required this.face,
  });

  final EndRevealDriver driver;
  final EndCard card;

  /// The face, filling the box, untilted.
  final Widget face;

  @override
  Widget build(BuildContext context) {
    final c = card;
    final reveal = driver.reveal!;
    final box = reveal.up[c.id]!, slot = reveal.backs[c.id]!;
    final parts = context.skin.parts;
    return IgnorePointer(
      child: revealPaint(
        driver,
        opacity: () => driver.isUp(c.id) ? 1 : 0,
        transform: (_) => _follow(driver, c, box),
        child: RevealTurn(
          driver: driver,
          value: () => driver.at(RevealBeat.turn, card: c.id),
          backAt: slot.shift(-box.topLeft),
          back: BoardCardBack(
            name: c.name,
            size: slot.size,
            portraitWidth: reveal.backPortrait,
            rect: slot,
            headerHeight: c.header,
            decodeAt: decodedBig(reveal, reveal.backPortrait),
          ),
          face: Stack(
            fit: StackFit.expand,
            children: [
              face,
              // The lantern's warm light on it, from the lantern's side.
              DecoratedBox(
                decoration: BoxDecoration(
                  backgroundBlendMode: BlendMode.screen,
                  gradient: RadialGradient(
                    center: _fromTheLantern,
                    radius: 1.1,
                    colors: [
                      parts.poolColor.withValues(alpha: parts.poolAlpha),
                      parts.poolColor.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const _fromTheLantern = Alignment(0.6, -0.7);
}

/// HANGED on a card the vote hanged, in a box of the card's first place
/// ([EndReveal.big]), turned as the card is: as wide as the card, it slams
/// down across the lower part of the back. It goes round with the card; by the
/// time the card is on its edge it has slid down to hang under the card's
/// foot, clear of the face and the role's name ([EndReveal.stamps]). It stays
/// there until the card goes home, and fades as it goes.
class RevealStamp extends StatelessWidget {
  const RevealStamp({super.key, required this.driver, required this.card});

  final EndRevealDriver driver;
  final EndCard card;

  /// How large the stamp comes down from, a share of its size (less where the
  /// card's part of the window is narrower).
  static const slamFrom = 1.5;

  double _beat(RevealBeat kind) => driver.at(kind, card: card.id);

  double _shown() => math.min(
    math.min(1.0, _beat(RevealBeat.stamp) * 2),
    1 - _beat(RevealBeat.unstamp),
  );

  /// The card's own turn, as the stamp on it goes: round to the edge, and
  /// back round from there.
  Matrix4? _round(Size size) {
    final v = RevealTurn.landed(_beat(RevealBeat.turn));
    if (v <= 0 || v >= 1) return null;
    return RevealTurn.turned(size, v, flat: true, face: PaperFlip.isFaceUp(v));
  }

  /// How far it is from where it landed to where it hangs: all the way once
  /// the card is on its edge.
  double _slid() => Motion.curve.transform(
    (RevealTurn.landed(_beat(RevealBeat.turn)) * 2).clamp(0.0, 1.0),
  );

  @override
  Widget build(BuildContext context) {
    final reveal = driver.reveal!;
    final big = reveal.big[card.id]!.first;
    final tilt = reveal.bigTurn[card.id]!;
    final turn = RevealMetrics.stampTurn * tilt.sign;
    final (:lands, :hangs, :room) = reveal.stamps[card.id]!;
    final most = math.max(
      1.0,
      math.min(
        slamFrom,
        room.width / EndMetrics.leaned(lands, turn + tilt).width,
      ),
    );

    // It lands hard: the landing's overshoot stops at its own size (its word
    // is never drawn smaller).
    double larger() => math.max(
      1.0,
      lerpDouble(most, 1, Motion.land.transform(_beat(RevealBeat.stamp)))!,
    );

    return IgnorePointer(
      child: revealPaint(
        driver,
        transform: (_) => _follow(driver, card, big),
        child: revealPaint(
          driver,
          transform: _round,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fromRect(
                rect: hangs,
                child: revealPaint(
                  driver,
                  opacity: _shown,
                  transform: (size) {
                    final at = Rect.lerp(lands, hangs, _slid())!;
                    return Matrix4.translationValues(
                      0,
                      at.center.dy - hangs.center.dy,
                      0,
                    )..multiply(
                      about(
                        size.center(Offset.zero),
                        scaled(larger() * at.width / hangs.width),
                      ),
                    );
                  },
                  child: InkStamp(
                    label: EndCopy.hangedStamp,
                    size: hangs.size,
                    turn: turn,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The force of HANGED hitting the card of [card]: its rays ([StampBurst]),
/// on the board behind every card, from the moment it lands until any card
/// moves on. The whole fan, or none where it has no room ([fits]).
class RevealRays extends StatelessWidget {
  const RevealRays({super.key, required this.driver, required this.card});

  final EndRevealDriver driver;
  final EndCard card;

  /// The share of its lines that must be seen for the fan to be drawn, and
  /// how much of one is a line seen.
  static const seenLines = 0.6;
  static const seenOf = 8.0;

  static StampBurst _burst(EndReveal reveal, int id, Color ink) {
    final big = reveal.big[id]!.first;
    final (:lands, :hangs, room: _) = reveal.stamps[id]!;
    return StampBurst(
      ink: ink,
      from: lands.center,
      clear: (Offset.zero & big.size).expandToInclude(
        EndMetrics.leaned(hangs, RevealMetrics.stampTurn),
      ),
    );
  }

  /// Whether the whole fan on the card [id] lies in the window, and enough of
  /// it between the cards to read as one.
  static bool fits(EndReveal reveal, EndBoardPlan plan, int id) {
    final big = reveal.big[id]!.first;
    final tilt = reveal.bigTurn[id]!;
    final window = Rect.fromLTWH(
      0,
      reveal.scroll,
      plan.boardWidth,
      plan.seenAtTop,
    ).deflate(StampBurst.lineWidth);
    final over = [
      for (final c in plan.cards)
        if (c.id != id) reveal.backs[c.id]!,
      for (final MapEntry(:key, value: at) in reveal.big.entries)
        if (key != id && reveal.of(RevealBeat.stamp, card: key) != null)
          at.first,
    ];
    final lines = _burst(reveal, id, const Color(0x00000000)).lines;
    var seen = 0;
    for (final (from, to) in lines) {
      final long = (to - from).distance;
      var clear = 0.0;
      for (var d = 0.5; d < long; d++) {
        final p = EndMetrics.turnedPoint(
          big.topLeft + Offset.lerp(from, to, d / long)!,
          big.center,
          tilt,
        );
        if (!window.contains(p)) return false;
        if (!over.any((r) => r.contains(p))) clear++;
      }
      if (clear >= seenOf) seen++;
    }
    return seen >= seenLines * lines.length;
  }

  @override
  Widget build(BuildContext context) {
    final reveal = driver.reveal!;
    double shown() {
      if (driver.at(RevealBeat.stamp, card: card.id) < 0.5) return 0;
      final moved =
          (reveal.of(RevealBeat.aside) ?? reveal.of(RevealBeat.drop)!).start;
      return driver.now < moved ? 1 : 0;
    }

    return IgnorePointer(
      child: revealPaint(
        driver,
        opacity: shown,
        child: Transform.rotate(
          angle: reveal.bigTurn[card.id]!,
          child: Drawn(
            DrawnKind.inkStamp,
            child: CustomPaint(
              painter: _burst(reveal, card.id, context.skin.paper.paper),
            ),
          ),
        ),
      ),
    );
  }
}

/// The Hunter's twine from his card to the friend he took, from the moment
/// that friend's card leaves its slot: it is drawn out to the card as it comes
/// up, stays tied to both, and lies where the board's own twine lies as they
/// land, which then takes over.
class RevealTie extends StatelessWidget {
  const RevealTie({
    super.key,
    required this.driver,
    required this.plan,
    required this.pick,
    required this.origin,
  });

  final EndRevealDriver driver;
  final EndBoardPlan plan;
  final EndPick pick;
  final Offset origin;

  @override
  Widget build(BuildContext context) {
    final ground = context.ground;
    return IgnorePointer(
      child: Transform.translate(
        offset: origin,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _TiePainter(
              driver,
              hunter: plan.card(pick.hunterId),
              taken: plan.card(pick.pickId),
              home: pickRoute(plan, pick),
              color: ground.text,
              shadow:
                  ground.elevation.card.layers.firstOrNull?.color ??
                  ground.shadow,
              lean:
                  OneLight.maybeOf(context)?.leanFor(pick.slip) ??
                  PaperLight.of(context),
            ),
          ),
        ),
      ),
    );
  }
}

/// The settled board's route of the Hunter's twine, clear of the other cards.
TwineRoute pickRoute(EndBoardPlan plan, EndPick pick) => TwineRoute.between(
  plan.card(pick.hunterId).rect,
  plan.card(pick.pickId).rect,
  avoid: [
    for (final c in plan.cards)
      if (c.id != pick.hunterId && c.id != pick.pickId) c.leaned,
  ],
);

class _TiePainter extends CustomPainter {
  _TiePainter(
    this.driver, {
    required this.hunter,
    required this.taken,
    required this.home,
    required this.color,
    required this.shadow,
    required this.lean,
  }) : super(repaint: driver.clock);

  final EndRevealDriver driver;
  final EndCard hunter;
  final EndCard taken;
  final TwineRoute home;
  final Color color;
  final Color shadow;
  final double lean;

  /// The point of [card] now that lies at [at] of its place up [big]; it goes
  /// round with the card as that turns.
  Offset _on(EndCard card, Rect big, Offset at) {
    final (:middle, :width, :turn) = _upAt(driver, card);
    final v = RevealTurn.landed(driver.at(RevealBeat.turn, card: card.id));
    final scale = width / big.width;
    final from = Offset(
      (at.dx - big.center.dx) * scale * math.cos(v * math.pi).abs(),
      (at.dy - big.center.dy) * scale,
    );
    return EndMetrics.turnedPoint(middle + from, middle, turn);
  }

  TwineRoute? _route() {
    final reveal = driver.reveal!;
    final drawn = driver.at(RevealBeat.tie, card: taken.id);
    if (drawn <= 0 || !driver.isUp(taken.id)) return null;
    final a = reveal.big[hunter.id]!.last, b = reveal.big[taken.id]!.last;
    final up = TwineRoute.between(
      a,
      b,
      avoid: [
        // Round HANGED, not behind it.
        if (reveal.stamps[hunter.id] case (:final hangs, lands: _, room: _))
          Rect.fromLTRB(a.left, a.bottom, a.right, a.top + hangs.bottom),
      ],
    );
    final down = Motion.curve.transform(
      driver.at(RevealBeat.drop, card: taken.id),
    );
    Offset middle(Offset from, Offset to) => Offset.lerp(from, to, 0.5)!;
    final from = Offset.lerp(_on(hunter, a, up.from), home.from, down)!;
    final to = Offset.lerp(_on(taken, b, up.to), home.to, down)!;
    final bend = Offset.lerp(
      up.control - middle(up.from, up.to),
      home.control - middle(home.from, home.to),
      down,
    )!;
    final whole = TwineRoute(from, middle(from, to) + bend, to);
    // The part of it drawn so far.
    return TwineRoute(
      from,
      Offset.lerp(from, whole.control, drawn)!,
      whole.at(drawn),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (_route() case final route?) {
      TwinePainter(
        route: route,
        kind: TwineKind.move,
        color: color,
        shadow: shadow,
        lean: lean,
      ).paint(canvas, size);
    }
  }

  @override
  bool shouldRepaint(_TiePainter old) =>
      driver != old.driver || color != old.color || shadow != old.shadow;
}

/// The banner, furled at the start: a roll lying on the roof, under where
/// the banner hangs ([restDrop] below its top). On its beat the roll is taken
/// up to the banner's top and across, then unrolls down, once, the sentence
/// whole from the start (only more of it is seen), and the roll is gone as
/// it reaches the foot. [height] is the banner's.
Widget revealUnroll(
  EndRevealDriver driver,
  Widget banner, {
  required double width,
  required double height,
  required double restDrop,
}) {
  final rollWidth = width - 2 * BannerSlice.margin;
  double p() => driver.at(RevealBeat.banner);
  double taken() => Motion.curve.transform((p() / _takenUp).clamp(0.0, 1.0));
  double open() => Motion.curve.transform(
    ((p() - _takenUp) / (1 - _takenUp)).clamp(0.0, 1.0),
  );
  return Stack(
    clipBehavior: Clip.none,
    children: [
      RepaintBoundary(
        child: ClipRect(
          clipper: _Unrolled(driver, () => open() * height),
          child: RepaintBoundary(child: banner),
        ),
      ),
      Positioned(
        top: 0,
        left: BannerSlice.margin,
        width: rollWidth,
        child: revealPaint(
          driver,
          opacity: () =>
              1 - ((open() - _rollGoes) / (1 - _rollGoes)).clamp(0.0, 1.0),
          transform: (size) {
            final y =
                lerpDouble(restDrop, 0, taken())! +
                open() * (height - FurledScroll.thickness);
            return Matrix4.translationValues(0, y, 0)..multiply(
              about(
                size.center(Offset.zero),
                Matrix4.diagonal3Values(
                  lerpDouble(_restShare, 1, taken())!,
                  1,
                  1,
                ),
              ),
            );
          },
          child: FurledScroll(width: rollWidth),
        ),
      ),
    ],
  );
}

/// The share of the banner's beat that takes the roll up, how wide it lies
/// at rest (a share of the banner's), and how far down it starts to go.
const _takenUp = 0.3;
const _restShare = 0.5;
const _rollGoes = 0.8;

class _Unrolled extends CustomClipper<Rect> {
  _Unrolled(this.driver, this.down) : super(reclip: driver.clock);

  final EndRevealDriver driver;
  final double Function() down;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-size.width, -size.height, size.width * 2, down());

  @override
  bool shouldReclip(_Unrolled old) => driver != old.driver;
}
