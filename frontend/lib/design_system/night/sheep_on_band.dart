import 'package:flutter/widgets.dart';

import '../skin/dress.dart';
import '../skin/skin.dart';
import 'board_layout.dart';
import 'counting_sheep.dart';

/// The night board ([child]) with the sheep on its band's top edge: on the
/// player's own paper, looking at the center's just over the gap. It is
/// drawn before the board, so every name, tag and card lies over it and its
/// feet stand in the papers' tears, in the air every board keeps over the
/// band; that air, the papers and so the sheep are the same on every phone at
/// the table ([BoardLayout]).
class SheepOnBand extends StatelessWidget {
  const SheepOnBand({
    super.key,
    required this.layout,
    required this.under,
    required this.child,
  });

  final BoardLayout layout;

  /// What the board leaves free under its band.
  final double under;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!context.dress.isPaper) return child;
    final parts = context.skin.parts;
    final own = layout.bandCell + 2 * BoardLayout.bandPaddingSide;
    final center = own + BoardLayout.placeGap;
    Offset feet(double x) => Offset(x, parts.deckleDepth);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: under,
          height: layout.bandHeight,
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
