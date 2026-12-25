import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../../design_system/board/board_pictures.dart';
import '../../../../design_system/board/board_sign.dart' show BoardPaper;
import '../../../../design_system/board/end_pieces.dart';
import '../../../../design_system/models/role.dart';
import '../../domain/end_bold_numbers.dart';
import '../../domain/end_bold_plan.dart';
import '../../domain/end_bold_words.dart';
import 'bold_end_measure.dart';

/// One card of the end, face up, as large as its box: the paper, the portrait,
/// the role's word on its own slip, and the hole of a shot.
class BoldEndCard extends StatelessWidget {
  const BoldEndCard({
    super.key,
    required this.card,
    required this.type,
    required this.front,
    required this.portrait,
    this.hole,
  });

  final BoldCard card;
  final BoldEndType type;
  final ui.Image? front;
  final ui.Image? portrait;

  /// On the board; null where nobody shot this friend.
  final Rect? hole;

  @override
  Widget build(BuildContext context) {
    final from = -card.box.topLeft;
    final color = card.dark ? BoardEndPaper.onDark : BoardPaper.ink;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: TintedPiece(
            front,
            shape: PieceShape.card,
            tint: card.dark ? BoardEndPaper.wineTint : null,
          ),
        ),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(BoldEnd.rim),
            child: RawImage(
              image: portrait,
              fit: BoxFit.cover,
              alignment: const Alignment(0, BoldEnd.portraitAt),
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
        if (hole case final hole?)
          Positioned.fromRect(rect: hole.shift(from), child: const TornHole()),
        Positioned.fromRect(
          rect: card.word.shift(from),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: card.dark ? BoardEndPaper.wine : BoardEndPaper.line,
              borderRadius: const BorderRadius.all(
                Radius.circular(BoldEnd.roleCorner),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (card.copied)
                  BoldLines(
                    [RoleId.doppelganger.displayName],
                    style: type.style(
                      BoldFace.role,
                      BoldEnd.role,
                      color: color,
                      height: BoldEnd.roleLine,
                    ),
                  ),
                BoldLines(
                  [card.role.displayName],
                  style: type.style(
                    BoldFace.role,
                    card.wordSize,
                    color: color,
                    height: BoldEnd.roleLine,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The sprig of a friend who won. Its picture grows toward the upper right: on
/// a card at the left of the board it is turned over.
class BoldEndSprig extends StatelessWidget {
  const BoldEndSprig({super.key, required this.sprig, required this.leftward});

  final ui.Image? sprig;
  final bool leftward;

  @override
  Widget build(BuildContext context) => Transform.flip(
    flipX: leftward,
    child: Transform.rotate(
      angle: BoldEnd.sprigTurn,
      child: RawImage(
        image: sprig,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.medium,
      ),
    ),
  );
}
