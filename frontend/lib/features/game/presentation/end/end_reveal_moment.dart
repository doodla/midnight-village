import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/board_pieces.dart';
import '../../../../design_system/primitives/death_mark.dart';
import '../../../../design_system/primitives/drawn.dart';
import '../../../../design_system/primitives/furled_scroll.dart';
import '../../../../design_system/primitives/paper_flip.dart';
import '../../../../design_system/primitives/sliced_art.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_board.dart';
import '../../domain/end_board_metrics.dart';
import '../../domain/end_reveal.dart';
import 'end_reveal.dart';

// The reveal's moment (split from end_reveal.dart): the board dimming, each
// dead card's twin up big and turning in the lantern's light, HANGED landing
// on its back, and the banner unrolling from its furl, once.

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
  // It leaves at its back's tilt and lands at its own.
  final from = driver.at(RevealBeat.drop, card: card.id) > 0
      ? card.angle
      : backAngleOf(card);
  return (
    middle: Offset.lerp(box.center, big.center, up)!,
    width: lerpDouble(box.width, big.width, up)!,
    turn: lerpDouble(from, reveal.bigTurn[card.id]!, up)!,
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
/// [EndReveal.up] (the card with its art filling it): it leaves its slot face
/// down, grows to its place in the window ([EndReveal.bigAt]) and to a tilt of
/// a few degrees, takes HANGED on its back ([RevealStamp]), turns face up in
/// the lantern's warm light, is held, and goes home to its slot, where the
/// card itself takes over.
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
    final box = reveal.up[c.id]!;
    final parts = context.skin.parts;
    return IgnorePointer(
      child: revealPaint(
        driver,
        opacity: () => driver.isUp(c.id) ? 1 - handOver(driver, c.id) : 0,
        transform: (_) => _follow(driver, c, box),
        child: RevealTurn(
          driver: driver,
          value: () => driver.at(RevealBeat.turn, card: c.id),
          backAt: Offset.zero & box.size,
          back: _back(reveal, box),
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

  /// Its back: the one its slot shows, growing into one of the face's own
  /// shape early in the lift, so the card keeps its shape as it turns.
  Widget _back(EndReveal reveal, Rect box) {
    final slot = reveal.backs[card.id]!;
    double grown() =>
        (driver.at(RevealBeat.lift, card: card.id) / _backGrows).clamp(0, 1);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fromRect(
          rect: slot.shift(-box.topLeft),
          child: revealPaint(
            driver,
            opacity: () => grown() < 1 ? 1 : 0,
            transform: (size) => about(
              size.center(Offset.zero),
              scaled(lerpDouble(1, box.width / slot.width, grown())!),
            ),
            child: _backOf(slot, reveal.backPortrait),
          ),
        ),
        Positioned.fill(
          child: revealPaint(
            driver,
            opacity: grown,
            child: _backOf(box, box.width - 2 * EndMetrics.portraitInset),
          ),
        ),
      ],
    );
  }

  Widget _backOf(Rect rect, double portrait) => BoardCardBack(
    name: card.name,
    size: rect.size,
    portraitWidth: portrait,
    rect: rect,
    headerHeight: card.header,
  );

  /// The share of the lift the back takes to grow into the face's shape.
  static const _backGrows = 0.5;

  static const _fromTheLantern = Alignment(0.6, -0.7);
}

/// HANGED on a card the vote hanged, in a box of the card's first place
/// ([EndReveal.big]), turned as the card is: as wide as the card, it slams
/// down across the lower part of the back, its force in rays out past the
/// card's edge ([StampBurst]). It goes round with the card; by the time the
/// card is on its edge it has slid down to hang under the card's foot, clear
/// of the face and the role's name ([EndReveal.stamps]). As the card moves on,
/// HANGED goes with it and fades; the rays are gone at once.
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
    final (:lands, :hangs, :room, :names) = reveal.stamps[card.id]!;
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
              Positioned.fill(
                child: revealPaint(
                  driver,
                  opacity: () => _beat(RevealBeat.unstamp) > 0 ? 0 : _shown(),
                  child: Drawn(
                    DrawnKind.inkStamp,
                    child: CustomPaint(
                      painter: StampBurst(
                        ink: context.skin.paper.paper,
                        from: lands.center,
                        clear: (Offset.zero & big.size).expandToInclude(
                          EndMetrics.leaned(hangs, turn),
                        ),
                        room: room.shift(-big.topLeft),
                        names: [for (final n in names) n.shift(-big.topLeft)],
                        turn: tilt,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fromRect(
                rect: hangs,
                child: revealPaint(
                  driver,
                  opacity: _shown,
                  transform: (size) =>
                      Matrix4.translationValues(
                        0,
                        (lands.top - hangs.top) * (1 - _slid()),
                        0,
                      )..multiply(
                        about(size.center(Offset.zero), scaled(larger())),
                      ),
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
