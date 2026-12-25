import 'package:flutter/widgets.dart';

import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/skin.dart';
import 'board_card.dart';
import 'board_pictures.dart';

/// The papers of the board before the game.
enum LobbyPaper { bone, navy, amber }

/// One paper with [child] laid on it, level, in the ink that reads there.
///
/// Until its own picture is cut it is a plain sheet of its colour; a bone sign
/// has its picture.
class PaperSheet extends StatelessWidget {
  const PaperSheet(this.paper, {super.key, required this.child});

  final LobbyPaper paper;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final navy = paper == LobbyPaper.navy;
    return ColoredBox(
      color: switch (paper) {
        LobbyPaper.bone => context.skin.ground(GroundKind.paper).ground,
        LobbyPaper.navy => context.skin.night.panel,
        LobbyPaper.amber => context.skin.night.accent,
      },
      child: GroundScope(
        ground: navy ? GroundKind.night : GroundKind.paper,
        child: child,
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
  Widget build(BuildContext context) => own
      ? const PaperSheet(LobbyPaper.amber, child: SizedBox.expand())
      : PieceAsset(
          shape: PieceShape.nearest(PieceShape.signs, size),
          name: 'sign',
        );
}

/// A nail's head, and a place nobody has taken yet.
class Nail extends StatelessWidget {
  const Nail({super.key});

  static const side = 9.0;

  /// Worn brass, so a free place is seen on the dark cloth.
  static const _head = Color(0xFFA88A5C);

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: side,
    child: DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, color: _head),
    ),
  );
}
