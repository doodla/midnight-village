import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../layout/space.dart';
import '../primitives/deckle.dart';
import '../primitives/deckled_paper.dart';
import '../primitives/fit_line.dart';
import '../primitives/layered_art.dart';
import '../primitives/mood.dart';
import '../primitives/paper_light.dart';
import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/elevation.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/skin.dart';
import '../skin/system_bars.dart';
import 'ambient.dart';

/// The screen over the app while the phone is held sideways (`Upright`): the
/// village lies on its side and turns up, and three words say it. It has no
/// control: turning the phone is the only way on.
class UprightSign extends StatelessWidget {
  const UprightSign({super.key});

  @override
  Widget build(BuildContext context) => GroundScope(
    ground: GroundKind.night,
    fill: true,
    child: DressScope(
      dress: Dress.paper,
      child: Builder(
        builder: (context) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: systemBarsOver(context.ground),
          child: PaperLight(
            lean: Mood.leanOf(MoodKind.night, context.skin.mood),
            child: SafeArea(
              minimum: const EdgeInsets.symmetric(
                horizontal: Space.md,
                vertical: Space.xs,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const AspectRatio(aspectRatio: 1, child: TurningVillage()),
                  const SizedBox(width: Space.xs),
                  Flexible(
                    child: Semantics(
                      container: true,
                      liveRegion: true,
                      child: FitWords(
                        '${CommonCopy.upright}',
                        maxLines: 1,
                        floor: ReadingFloor.act,
                        style: context.skin.typography.headline.copyWith(
                          color: context.ground.text,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The night village on a tall sheet of torn paper, in a square it can turn
/// in. It lies on its side, turns up and stands ([Motion.villageTurns]), and
/// is on its side again without ever turning the wrong way. At rest, and with
/// reduced motion, it lies: the village standing wrong is what asks.
class TurningVillage extends StatelessWidget {
  const TurningVillage({super.key});

  /// Of the sheet's width to its height: the moon is whole in the picture.
  static const _tall = 0.7;

  /// Of the square's side to the sheet's height: its corners stay in the
  /// square all the way round.
  static final _within = 1 / math.sqrt(1 + _tall * _tall);

  /// The part of the scene shown, 504 by 720 of its 768 by 1024: from the lit
  /// house to the moon's far side, the houses' feet near the sheet's.
  static const _houses = Alignment(0.76, -0.87);

  static const _id = #uprightVillage;

  /// How far from upright at [t] of the loop, its top to the left.
  static double angleAt(double t) => t >= Motion.villageLies.begin
      ? -math.pi / 2
      : -math.pi / 2 * (1 - Motion.villageTurns.transform(t));

  static double inkAt(double t) => t >= Motion.villageLies.begin
      ? Motion.villageLies.transform(t)
      : 1 - Motion.villageGoes.transform(t);

  @override
  Widget build(BuildContext context) {
    final parts = context.skin.parts;
    return FractionallySizedBox(
      heightFactor: _within,
      child: Center(
        child: AspectRatio(
          aspectRatio: _tall,
          child: Ambient(
            id: 'upright',
            still: 0,
            reverse: false,
            curve: Curves.linear,
            cycles: 3,
            builder: (context, loop, child) => FadeTransition(
              opacity: loop.drive(Animatable.fromCallback(inkAt)),
              child: CustomPaint(
                painter: _TurningShadow(
                  loop,
                  DeckleBorder(
                    seed: deckleSeed(_id),
                    depth: parts.deckleDepth,
                    step: parts.deckleStep,
                  ),
                  context.ground.elevation.raised.litBy(context),
                ),
                child: RotationTransition(
                  turns: loop.drive(
                    Animatable.fromCallback((t) => angleAt(t) / (2 * math.pi)),
                  ),
                  child: child,
                ),
              ),
            ),
            child: RepaintBoundary(
              child: DecoratedBox(
                decoration: deckledPaper(
                  context,
                  fill: context.skin.night.paper,
                  id: _id,
                  edgeLine: false,
                ),
                child: const Padding(
                  padding: EdgeInsets.all(Space.xs),
                  child: DeckledPicture(
                    id: #uprightPicture,
                    elevation: Elevation.none,
                    child: FractionallySizedBox(
                      widthFactor: 768 / 504,
                      heightFactor: 1024 / 720,
                      alignment: _houses,
                      child: LayeredArt(LayeredSceneId.nightVillage),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the turning sheet casts: the light stays where it is, so the shadow
/// turns with the sheet and still falls the same way.
class _TurningShadow extends CustomPainter {
  _TurningShadow(this.loop, this.shape, this.shadows) : super(repaint: loop);

  final Animation<double> loop;
  final DeckleBorder shape;
  final List<BoxShadow> shadows;

  @override
  void paint(Canvas canvas, Size size) {
    final path = shape.getOuterPath(
      Rect.fromCenter(
        center: Offset.zero,
        width: size.width,
        height: size.height,
      ),
    );
    final angle = TurningVillage.angleAt(loop.value);
    for (final shadow in shadows) {
      final at = size.center(shadow.offset);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(angle)
        ..drawPath(path, Paint()..color = shadow.color)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_TurningShadow old) =>
      old.loop != loop || old.shape != shape || old.shadows != shadows;
}
