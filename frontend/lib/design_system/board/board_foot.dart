import 'package:flutter/widgets.dart';

import '../feel/phase_change.dart';
import '../layout/space.dart';
import '../night/night_frame.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import 'board_places.dart';

/// The main button on the ground under the board: as wide as today's, set
/// smaller where the ground is lower than it.
class BoardFoot extends StatelessWidget {
  const BoardFoot({super.key, required this.places, required this.child});

  final BoardPlaces places;
  final Widget child;

  static const _most = 420.0;

  /// The height of the button at plain text, and what stays free around it.
  static const _button = 56.0;
  static const _edge = 10.0;

  @override
  Widget build(BuildContext context) => DressScope(
    dress: Dress.paper,
    child: GroundScope(
      ground: GroundKind.night,
      child: MediaQuery.withClampedTextScaling(
        // Words no larger than the place holds, so the button stays wide.
        maxScaleFactor: ((places.foot - _edge) / _button).clamp(
          1.0,
          NightFrame.buttonScale,
        ),
        child: Container(
          alignment: Alignment.center,
          // The button's own edge and shadow stay on the screen.
          padding: const EdgeInsets.only(top: 2, bottom: 8),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: (places.size.width - 2 * Space.gutter).clamp(0.0, _most),
              child: ChangePart(name: ScreenPart.foot, child: child),
            ),
          ),
        ),
      ),
    ),
  );
}
