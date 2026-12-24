import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'held_face.dart';

/// Where a held [face] lies over the screen: over the touch, its lower edge
/// at the end of [above], or under it from the start of [below] when there is
/// more room there. As tall as its words and picture need; with a [sheet],
/// that times its width at text size 1 (more at a larger one), the same
/// whatever the secret. Never more than the room.
class HeldFacePlace extends StatelessWidget {
  const HeldFacePlace({
    super.key,
    required this.left,
    required this.width,
    required this.above,
    required this.below,
    required this.screen,
    required this.sheet,
    required this.face,
  });

  final double left;
  final double width;
  final ({double from, double to}) above;
  final ({double from, double to}) below;

  /// The screen's height.
  final double screen;
  final double? sheet;
  final HeldFace face;

  @override
  Widget build(BuildContext context) {
    final over = above.to - above.from;
    final under = below.to - below.from;
    final room = math.max(0.0, math.max(over, under));
    final text = MediaQuery.textScalerOf(
      context,
    ).scale(1).clamp(1, HeldFace.maxTextScale);
    final laid = IgnorePointer(
      child: ConstrainedBox(
        constraints: switch (sheet) {
          final shape? => BoxConstraints.tightFor(
            height: math.min(room, width * shape * text),
          ),
          null => BoxConstraints(maxHeight: room),
        },
        child: face,
      ),
    );
    return Stack(
      children: [
        if (over >= under)
          Positioned(
            left: left,
            width: width,
            bottom: screen - above.to,
            child: laid,
          )
        else
          Positioned(left: left, width: width, top: below.from, child: laid),
      ],
    );
  }
}
