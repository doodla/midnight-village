import 'package:flutter/widgets.dart';

import '../../../../design_system/primitives/board_pieces.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_board.dart';
import '../../domain/end_reveal.dart';
import 'end_cards.dart';
import 'end_reveal.dart';

/// The lantern's light over the settled board ([BoardLight]), in the board's
/// own coordinates: its darkening leaves out the hanged cards, which stay as
/// bright as the lantern shows them. In the reveal a hanged card's back is as
/// dark as every other (no back says who hangs) until the card takes over
/// from its twin.
class EndLight extends StatelessWidget {
  const EndLight({super.key, required this.plan});

  final EndBoardPlan plan;

  @override
  Widget build(BuildContext context) {
    final marks = EndMarksScope.of(context);
    final driver = EndRevealScope.maybeOf(context);
    final corner = Radius.circular(context.skin.shape.radiusTiny);
    final hanged = {
      for (final c in plan.cards)
        if (c.hanged)
          c.id: _shapeOf(c, corner, marks.gone(c.id) ? c.leftAngle : c.angle),
    };
    Widget light(List<Rect> pools) => BoardLight(
      size: Size(plan.boardWidth, plan.boardHeight),
      light: plan.light,
      pools: pools,
    );
    Widget round(Widget light) =>
        ClipPath(clipper: _Around([...hanged.values]), child: light);
    final lit = round(light([for (final c in plan.pool) c.rect]));
    if (driver == null) return lit;
    return Stack(
      children: [
        Positioned.fill(child: revealPool(driver, round(light(const [])), lit)),
        for (final MapEntry(key: id, value: shape) in hanged.entries)
          Positioned.fill(
            child: revealPaint(
              driver,
              opacity: () => driver.at(RevealBeat.drop, card: id) < 1 ? 1 : 0,
              child: ClipPath(clipper: _On(shape), child: light(const [])),
            ),
          ),
      ],
    );
  }

  /// [c] as it lies at [angle], with the seal pinned over its corner.
  static Path _shapeOf(EndCard c, Radius corner, double angle) {
    final card = (Path()..addRRect(RRect.fromRectAndRadius(c.rect, corner)))
        .transform(about(c.rect.center, Matrix4.rotationZ(angle)).storage);
    final seal = c.sealRect;
    return seal == null
        ? card
        : Path.combine(PathOperation.union, card, Path()..addOval(seal));
  }
}

class _Around extends CustomClipper<Path> {
  const _Around(this.shapes);

  final List<Path> shapes;

  @override
  Path getClip(Size size) => shapes.fold(
    Path()..addRect(Offset.zero & size),
    (all, shape) => Path.combine(PathOperation.difference, all, shape),
  );

  @override
  bool shouldReclip(_Around old) => true;
}

class _On extends CustomClipper<Path> {
  const _On(this.shape);

  final Path shape;

  @override
  Path getClip(Size size) => shape;

  @override
  bool shouldReclip(_On old) => true;
}
