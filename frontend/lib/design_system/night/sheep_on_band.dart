import 'package:flutter/widgets.dart';

import '../skin/dress.dart';
import '../skin/skin.dart';
import 'board_layout.dart';
import 'counting_sheep.dart';

/// The board's band ([child]: the player's own paper and the center's, side
/// by side) with the sheep on its top edge: on the own paper, looking at the
/// center's just over the gap. It stands behind both, its feet in their tears,
/// in the air every board keeps over the band; that air, the papers and so
/// the sheep are the same on every phone at the table ([BoardLayout]).
class SheepOnBand extends StatelessWidget {
  const SheepOnBand({super.key, required this.layout, required this.child});

  final BoardLayout layout;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!context.dress.isPaper) return child;
    final parts = context.skin.parts;
    final own = layout.bandCell + 2 * BoardLayout.bandPaddingSide;
    final center = own + BoardLayout.placeGap;
    Offset feet(double x) => Offset(x, parts.deckleDepth);
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: Center(
            child: SizedBox(
              width: BoardLayout.bandWidth(layout.bandCell),
              height: layout.bandHeight,
              child: CountingSheep(
                ends: (
                  feet(own / 2),
                  feet(center + CountingSheep.widthFor(parts.sheep) / 2),
                ),
                height: parts.sheep,
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}
