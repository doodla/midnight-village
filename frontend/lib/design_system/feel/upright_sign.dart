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
              child: LayoutBuilder(
                builder: (context, room) => Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // On a nearly square screen keep at least half the
                    // row for the words. Elsewhere the sheet stays as
                    // tall as the safe area, as before.
                    SizedBox.square(
                      dimension: math.min(
                        room.maxHeight,
                        (room.maxWidth - Space.xs) / 2,
                      ),
                      child: const TurningVillage(),
                    ),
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
    ),
  );
}

/// The night village on a tall sheet of torn paper, in a square it can turn
/// in. It lies on its side, turns up once ([Motion.villageTurns]) and rests
/// standing for a good while before it lies there again, never turning the
/// wrong way. With reduced motion it lies still: the village standing wrong
/// is what asks.
class TurningVillage extends StatefulWidget {
  const TurningVillage({super.key});

  /// How far from upright at [t] of the loop, its top to the left. It has
  /// [stood] before, or it lies from the first frame.
  static double angleAt(double t, {required bool stood}) =>
      stood && t < Motion.villageGoes.end
      ? 0
      : -math.pi / 2 * (1 - Motion.villageTurns.transform(t));

  static double inkAt(double t, {required bool stood}) => !stood
      ? 1
      : t < Motion.villageGoes.end
      ? 1 - Motion.villageGoes.transform(t)
      : Motion.villageLies.transform(t);

  @override
  State<TurningVillage> createState() => _TurningVillageState();
}

class _TurningVillageState extends State<TurningVillage> {
  /// Of the sheet's width to its height: the moon is whole in the picture.
  static const _tall = 0.7;

  /// Of the square's side to the sheet's height: its corners stay in the
  /// square all the way round.
  static final _within = 1 / math.sqrt(1 + _tall * _tall);

  /// The part of the scene shown, 504 by 720 of its 768 by 1024: from the lit
  /// house to the moon's far side, the houses' feet near the sheet's.
  static const _houses = Alignment(0.76, -0.87);

  static const _id = #uprightVillage;

  var _stood = false;
  Animation<double>? _loop;

  void _follow(Animation<double> loop) {
    if (identical(loop, _loop)) return;
    _loop?.removeStatusListener(_ended);
    _loop = loop..addStatusListener(_ended);
  }

  void _ended(AnimationStatus status) => _stood |= status.isCompleted;

  @override
  void dispose() {
    _loop?.removeStatusListener(_ended);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: _within,
    child: Center(
      child: AspectRatio(
        aspectRatio: _tall,
        child: MediaQuery.disableAnimationsOf(context)
            ? _turned(
                context,
                const AlwaysStoppedAnimation(-math.pi / 2),
                _sheet(context),
              )
            : Ambient(
                id: 'upright',
                still: 1,
                reverse: false,
                curve: Curves.linear,
                builder: (context, loop, child) {
                  _follow(loop);
                  return FadeTransition(
                    opacity: loop.drive(
                      Animatable.fromCallback(
                        (t) => TurningVillage.inkAt(t, stood: _stood),
                      ),
                    ),
                    child: _turned(
                      context,
                      loop.drive(
                        Animatable.fromCallback(
                          (t) => TurningVillage.angleAt(t, stood: _stood),
                        ),
                      ),
                      child!,
                    ),
                  );
                },
                child: _sheet(context),
              ),
      ),
    ),
  );

  Widget _turned(BuildContext context, Animation<double> angle, Widget sheet) {
    final parts = context.skin.parts;
    return CustomPaint(
      painter: _TurningShadow(
        angle,
        DeckleBorder(
          seed: deckleSeed(_id),
          depth: parts.deckleDepth,
          step: parts.deckleStep,
        ),
        context.ground.elevation.raised.litBy(context),
      ),
      child: RotationTransition(
        turns: angle.drive(Tween(begin: 0, end: 1 / (2 * math.pi))),
        child: sheet,
      ),
    );
  }

  Widget _sheet(BuildContext context) => RepaintBoundary(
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
  );
}

/// What the turning sheet casts: the light stays where it is, so the shadow
/// turns with the sheet and still falls the same way.
class _TurningShadow extends CustomPainter {
  _TurningShadow(this.angle, this.shape, this.shadows) : super(repaint: angle);

  final Animation<double> angle;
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
    for (final shadow in shadows) {
      final at = size.center(shadow.offset);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(angle.value)
        ..drawPath(path, Paint()..color = shadow.color)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_TurningShadow old) =>
      old.angle != angle || old.shape != shape || old.shadows != shadows;
}
