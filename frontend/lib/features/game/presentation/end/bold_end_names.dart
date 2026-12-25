import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../../design_system/board/board_pictures.dart';
import '../../../../design_system/board/board_sign.dart' show BoardPaper;
import '../../../../design_system/board/end_pieces.dart';
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_bold_numbers.dart';
import '../../domain/end_bold_votes.dart';
import '../../domain/end_bold_words.dart';
import 'bold_end_measure.dart';

/// A friend's token on its dark disc.
class _Token extends StatelessWidget {
  const _Token(this.image, {required this.size, this.ringed = false});

  final ui.Image? image;
  final double size;

  /// A pale line round it, on an arrow as dark as the disc.
  final bool ringed;

  static const _share = 0.8;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: BoardPaper.disc,
      shape: BoxShape.circle,
      border: ringed
          ? Border.all(color: BoardEndPaper.ring, width: BoldEnd.ring)
          : null,
    ),
    child: RawImage(
      image: image,
      width: size * _share,
      height: size * _share,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    ),
  );
}

/// A friend's name on its paper under their card: red paper if they are dead,
/// the viewer's own amber.
class BoldEndName extends StatelessWidget {
  const BoldEndName({
    super.key,
    required this.place,
    required this.type,
    required this.paper,
    required this.shape,
    required this.token,
  });

  final BoldPlace place;
  final BoldEndType type;
  final ui.Image? paper;
  final PieceShape shape;
  final ui.Image? token;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        child: TintedPiece(
          paper,
          shape: shape,
          tint: place.dead ? BoardEndPaper.wineTint : null,
        ),
      ),
      Positioned.fill(
        left: BoldMetrics.nameLeft,
        child: Row(
          children: [
            _Token(token, size: BoldMetrics.nameSign(place.textSize)),
            const SizedBox(width: BoldMetrics.between),
            Flexible(
              child: BoldLines(
                place.lines,
                align: TextAlign.left,
                style: type.style(
                  BoldFace.name,
                  place.textSize,
                  height: BoldMetrics.nameLine,
                  color: place.dead ? BoardEndPaper.onDark : BoardPaper.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

/// A friend's vote: an arrow from behind their name with whom they voted for.
class BoldEndArrow extends StatelessWidget {
  const BoldEndArrow({
    super.key,
    required this.arrow,
    required this.nameSize,
    required this.type,
    required this.token,
  });

  final BoldArrow arrow;

  /// The table's, which gives the token its size.
  final double nameSize;
  final BoldEndType type;

  /// Of the one it points to.
  final ui.Image? token;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        child: VoteDart(
          color: arrow.red ? BoardEndPaper.wine : BoardEndPaper.blue,
          point: BoldEnd.point,
          line: BoldEnd.arrowLine,
        ),
      ),
      Positioned.fill(
        left: BoldMetrics.arrowLeft,
        child: Row(
          children: [
            if (arrow.says == BoldSays.signAndName) ...[
              _Token(
                token,
                size: BoldMetrics.arrowSign(nameSize),
                ringed: true,
              ),
              const SizedBox(width: BoldMetrics.between),
            ],
            Flexible(
              child: BoldLines(
                arrow.lines,
                align: TextAlign.left,
                style: type.style(
                  BoldFace.name,
                  arrow.textSize,
                  height: BoldMetrics.arrowLine,
                  color: BoardEndPaper.onDark,
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

/// The mark on a friend who wants to play again, or has left the table.
class BoldEndStamp extends StatelessWidget {
  const BoldEndStamp({super.key, required this.type, required this.gone});

  final BoldEndType type;
  final bool gone;

  static Words _word(bool gone) => gone ? EndCopy.leftTag : EndCopy.againTag;

  static Size size(BoldEndType type, {required bool gone}) => Size(
    type.wide(BoldFace.role, _word(gone), BoldEnd.stamp) +
        2 * BoldEnd.stampRoom,
    BoldEnd.stampTall,
  );

  @override
  Widget build(BuildContext context) {
    final parts = context.skin.parts;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: gone ? parts.goneStamp : parts.againStamp,
        border: Border.all(color: BoardEndPaper.line, width: BoldEnd.ring),
        borderRadius: const BorderRadius.all(
          Radius.circular(BoldEnd.roleCorner),
        ),
      ),
      child: Center(
        child: BoldLines(
          [_word(gone)],
          style: type.style(
            BoldFace.role,
            BoldEnd.stamp,
            color: BoardEndPaper.onDark,
          ),
        ),
      ),
    );
  }
}
