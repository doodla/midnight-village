import 'package:material_ui/material_ui.dart';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/skin/skin.dart';
import '../../../design_system/primitives/dots.dart';

/// Who is here of how many, at a table set for a number (02, host and guests
/// alike): "3 of 8" and an empty seat for each place not taken; the players'
/// rows under it are the others. Never card arithmetic. 03 says the words
/// alone, under "Players".
class SeatsLine extends StatelessWidget {
  const SeatsLine({super.key, required this.present, required this.seats});

  final int present;
  final int seats;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ground = context.ground;
    return Row(
      spacing: Space.md,
      children: [
        Text(
          TableCopy.seated.fill({'d': present, 'n': seats}),
          style: skin.typography.title.copyWith(color: ground.text),
        ),
        Expanded(
          child: ExcludeSemantics(
            child: Wrap(
              spacing: Space.xs,
              runSpacing: Space.xs,
              children: [
                for (var i = present; i < seats; i++)
                  SeatDot(
                    taken: false,
                    side: Sizes.seat,
                    ink: ground.text,
                    outline: ground.outline,
                    stroke: skin.shape.stroke,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
