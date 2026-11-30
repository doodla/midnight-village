import 'package:flutter/widgets.dart';

import '../feel/press.dart';
import '../feel/press_paint.dart';
import '../layout/space.dart';
import '../skin/elevation.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/skin.dart';
import '../skin/skin_tilt.dart';
import '../skin/dress.dart';
import 'deckled_paper.dart';
import 'paper_pin.dart';

/// How high a [PaperCard] lies.
enum PaperLift { card, raised, slab, heroSlab }

/// A piece of paper on the ground: a panel, a code, a role card. Its content
/// is on paper ([GroundKind.paper]), so text and tokens in it take paper's ink.
/// [tilt] turns it by one of the skin's tilts.
class PaperCard extends StatelessWidget {
  const PaperCard({
    super.key,
    required this.child,
    this.lift = PaperLift.card,
    this.padding = const EdgeInsets.all(Space.md),
    this.tilt = Tilt.none,
    this.pinned = false,
    this.id,
    this.press,
  });

  final Widget child;
  final PaperLift lift;
  final EdgeInsetsGeometry padding;
  final Tilt tilt;

  /// A notice pinned up: a flat pin through each top corner (dressed up; a
  /// plain screen's card is a plain card).
  final bool pinned;

  /// What seeds the torn edge (the same piece is torn the same on every
  /// build); the lift's name where none is given.
  final Object? id;

  /// A finger's press (`Pressable`), when the card takes a tap: it sinks
  /// toward its shadow, which tightens, by paint alone, as a panel does.
  final Animation<double>? press;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final elevation = context.ground.elevation;
    final rest = switch (lift) {
      PaperLift.card => elevation.card,
      PaperLift.raised => elevation.raised,
      PaperLift.slab => elevation.slab,
      PaperLift.heroSlab => elevation.heroSlab,
    };
    Decoration paper(Elevation elevation) => deckledPaper(
      context,
      fill: context.ground.paper,
      id: id ?? (lift, #card),
      depth: pinned ? skin.parts.pinnedDepth : skin.parts.deckleDepth,
      step: pinned ? skin.parts.pinnedStep : skin.parts.deckleStep,
      elevation: elevation,
    );
    final content = Padding(
      padding: padding,
      child: GroundScope(ground: GroundKind.paper, child: child),
    );
    final press = this.press;
    final keep = skin.shape.pressKeep;
    final Widget card = press == null
        ? DecoratedBox(decoration: paper(rest), child: content)
        : PressSink(
            press: press,
            by: rest.travel(keep),
            child: PressDecoration(
              press: press,
              rest: paper(rest),
              down: paper(rest.pressed(keep)),
              child: content,
            ),
          );
    final angle = skin.tilt.angle(tilt);
    final shown = angle == 0
        ? card
        : Transform.rotate(angle: angle, child: card);
    if (!pinned || !context.dress.isPaper) return shown;
    final pin = skin.paper.text;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        shown,
        Positioned(
          top: -2,
          left: Space.lg,
          child: PaperPin(ink: pin, size: skin.parts.pinCardSize),
        ),
        Positioned(
          top: -2,
          right: Space.lg,
          child: PaperPin(ink: pin, size: skin.parts.pinCardSize),
        ),
      ],
    );
  }
}
