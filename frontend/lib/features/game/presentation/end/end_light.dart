import 'package:flutter/widgets.dart';

import '../../../../design_system/primitives/board_pieces.dart';
import '../../domain/end_board.dart';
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
    final hanged = [
      for (final c in plan.cards)
        if (c.hanged)
          (
            card: c.rect,
            angle: marks.gone(c.id) ? c.leftAngle : c.angle,
            seal: c.sealRect,
            open: driver == null ? null : () => handOver(driver, c.id),
          ),
    ];
    Widget light(List<Rect> pools) => BoardLight(
      size: Size(plan.boardWidth, plan.boardHeight),
      light: plan.light,
      pools: pools,
      gaps: hanged,
      clock: hanged.isEmpty ? null : driver?.clock,
    );
    final lit = light([for (final c in plan.pool) c.rect]);
    return driver == null ? lit : revealPool(driver, light(const []), lit);
  }
}
