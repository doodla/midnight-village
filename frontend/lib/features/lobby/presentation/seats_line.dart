import 'package:material_ui/material_ui.dart';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/skin/skin.dart';
import '../../../design_system/primitives/dots.dart';

/// Who is here of how many, at a table set for a number (03, host and guests
/// alike; 02 shows it as its street): "3 of 8" and a seat for each, the taken ones filled. The
/// one way the table's wait is said; never card arithmetic.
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
                for (var i = 0; i < seats; i++)
                  SeatDot(
                    taken: i < present,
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
