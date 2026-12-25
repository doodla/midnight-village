import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import 'board_card.dart';
import 'board_pictures.dart';

/// The papers of the board before the game.
enum LobbyPaper { bone, navy, amber, red, dusk }

/// One paper with [child] laid on it, level, in the ink that reads there: torn
/// edge, grain and shadow are its picture's.
class PaperSheet extends StatelessWidget {
  const PaperSheet(this.paper, {super.key, required this.child});

  final LobbyPaper paper;
  final Widget child;

  /// The shapes each paper is cut in.
  static const _shapes = {
    LobbyPaper.bone: (
      'bone',
      [
        PieceShape.sheet200,
        PieceShape.strip330,
        PieceShape.chip106,
        PieceShape.strip166,
      ],
    ),
    LobbyPaper.dusk: ('dusk', [PieceShape.tab84low, PieceShape.chip106]),
    LobbyPaper.navy: (
      'navy',
      [
        PieceShape.sheet125,
        PieceShape.sheet176,
        PieceShape.strip330,
        PieceShape.sheet350,
        PieceShape.tab84,
      ],
    ),
    LobbyPaper.amber: ('own', [PieceShape.strip330]),
    LobbyPaper.red: ('red', [PieceShape.strip330low]),
  };

  @override
  Widget build(BuildContext context) {
    final (name, shapes) = _shapes[paper]!;
    final dark = paper != LobbyPaper.bone && paper != LobbyPaper.amber;
    return LayoutBuilder(
      builder: (context, room) => Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          PieceAsset(
            shape: PieceShape.closest(shapes, room.biggest),
            name: name,
          ),
          GroundScope(
            ground: dark ? GroundKind.night : GroundKind.paper,
            child: child,
          ),
        ],
      ),
    );
  }
}

/// The strip a name stands on, [size] large.
class SignPaper extends StatelessWidget {
  const SignPaper({super.key, required this.own, required this.size});

  final bool own;
  final Size size;

  @override
  Widget build(BuildContext context) => PieceAsset(
    shape: PieceShape.nearest(
      own ? const [PieceShape.sign66, PieceShape.sign150] : PieceShape.signs,
      size,
    ),
    name: own ? 'own' : 'sign',
  );
}

/// A nail's head, and a place nobody has taken yet.
class Nail extends StatelessWidget {
  const Nail({super.key});

  static const side = 6.0;

  /// Iron with the lantern's light on one side, so a free place is seen on the
  /// dark cloth.
  static const _head = RadialGradient(
    center: Alignment(0.35, -0.5),
    radius: 0.9,
    colors: [Color(0xFFE3C9A0), Color(0xFF7D6A5C), Color(0xFF2E2838)],
    stops: [0, 0.45, 1],
  );

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: side,
    child: DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: _head),
    ),
  );
}

/// The nails a paper hangs on: one in the middle of its upper edge, or, for a
/// [wide] one, one near each end. Laid over the paper, so it dips under a
/// finger and they do not.
class Nails extends StatelessWidget {
  const Nails({super.key, this.wide = false, this.down = Space.xs});

  final bool wide;

  /// How far under the paper's upper edge.
  final double down;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Padding(
      padding: EdgeInsets.fromLTRB(Space.xxl, down, Space.xxl, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: wide
            ? MainAxisAlignment.spaceBetween
            : MainAxisAlignment.center,
        children: [const Nail(), if (wide) const Nail()],
      ),
    ),
  );
}
