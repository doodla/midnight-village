import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import 'notice.dart';

/// What a player sees where a widget broke, in place of Flutter's grey box: a
/// screen that broke is the night's ground with the lantern out and "Try
/// again" ([startOver]: the app opens where the server says the player is); a
/// smaller part is left out, and the rest of the screen goes on. Nothing is
/// tried by itself, so an error that comes back makes no loop.
class BrokenPart extends StatelessWidget {
  const BrokenPart({super.key, required this.startOver});

  final VoidCallback startOver;

  /// The share of the screen, both ways, from which a part is the screen.
  static const _screen = 0.6;

  @override
  Widget build(BuildContext context) {
    // The sign itself broke.
    if (context.findAncestorWidgetOfExactType<BrokenPart>() != null) {
      return const SizedBox.shrink();
    }
    final view = View.of(context);
    final screen = view.physicalSize / view.devicePixelRatio;
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.biggest;
        if (!room.isFinite ||
            room.width < screen.width * _screen ||
            room.height < screen.height * _screen) {
          return const SizedBox.shrink();
        }
        return DressScope(
          dress: Dress.paper,
          child: GroundScope(
            ground: GroundKind.night,
            fill: true,
            child: Center(
              child: LostSign(spoken: SpokenCopy.broke, onRetry: startOver),
            ),
          ),
        );
      },
    );
  }
}

/// Draws a [BrokenPart] where a build throws; a debug build keeps Flutter's
/// red page, with the error's words.
void drawBrokenParts(VoidCallback startOver) {
  if (kDebugMode) return;
  ErrorWidget.builder = (_) => BrokenPart(startOver: startOver);
}
