import 'package:flutter/widgets.dart';

import '../primitives/screen_frame.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import 'board_foot.dart';
import 'board_ground.dart';
import 'board_hour.dart';
import 'board_places.dart';

/// A page of the painted board before the game, at dusk: the ground, what the
/// page lays on it ([layer], told the whole screen's size and how high the foot
/// reaches), and the page's [foot] on the ground under the cloth. It comes up
/// whole, once the ground's pictures are unpacked.
///
/// The one place where these pages put the ground under themselves.
class BoardStage extends StatefulWidget {
  const BoardStage({
    super.key,
    required this.foot,
    required this.layer,
    this.onStill,
  });

  final Widget foot;
  final Widget Function(BuildContext context, Size size, double foot) layer;

  /// As `BoardGround.onStill`.
  final VoidCallback? onStill;

  @override
  State<BoardStage> createState() => _BoardStageState();
}

class _BoardStageState extends State<BoardStage> {
  var _grounded = false;

  static double _ground(Size screen) {
    final shape = BoardShape.nearest(screen);
    return shape.foot * screen.height / shape.size.height;
  }

  @override
  Widget build(BuildContext context) => GroundScope(
    ground: GroundKind.night,
    child: DressScope(
      dress: Dress.paper,
      child: FrameMark(
        child: ColoredBox(
          color: const Color(0xFF14172F),
          child: BoardWithFoot(
            ground: _ground,
            foot: Visibility(
              visible: _grounded,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: widget.foot,
            ),
            board: (context, foot) => LayoutBuilder(
              builder: (context, room) => Offstage(
                offstage: !_grounded,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    BoardGround(
                      places: BoardPlaces(size: room.biggest, friends: 1),
                      hour: BoardHour.dusk,
                      onReady: () => setState(() => _grounded = true),
                      onStill: (_) => widget.onStill?.call(),
                    ),
                    Positioned.fill(
                      child: widget.layer(context, room.biggest, foot),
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
