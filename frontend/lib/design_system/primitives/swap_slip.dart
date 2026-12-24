import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../models/swap_words.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import 'art_picture.dart';
import 'board_pieces.dart';
import 'fit_line.dart';
import 'paper_piece.dart';

/// One swap of the night on a strip of paper: the face of the role that did
/// it, who did it, and the two whose cards changed, one over the other with a
/// pair of arrows beside them. The one row grammar for a swap, wherever the
/// app tells one. Quiet paper when the card never moved ([SwapWords.stayed]).
class SwapSlip extends StatelessWidget {
  const SwapSlip({super.key, required this.words, required this.width});

  final SwapWords words;
  final double width;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final part = words.role == null ? PaperPart.nameTag : PaperPart.scrap;
    final onPaper = context.dress.isPaper;
    final ink = onPaper ? PaperPiece.inkOf(context, part) : context.ground.text;
    final style = skin.typography.name.copyWith(color: ink);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final painter = TextPainter(
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    );
    double widthOf(String text) {
      painter
        ..text = TextSpan(text: text, style: style)
        ..layout();
      return painter.width;
    }

    widthOf(words.doer ?? EndCopy.cardStayed);
    final fit = SwapFit.of(
      words,
      room: width,
      nameLine: painter.height,
      measure: widthOf,
    );
    painter.dispose();
    Widget line(String text) =>
        FitLine(text, style: style, alignment: Alignment.centerLeft);
    Widget block(List<String> lines) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final l in lines) line(l)],
    );
    Widget paper(Widget child, {required double down}) {
      final padded = Padding(
        padding: EdgeInsets.symmetric(
          horizontal: SwapFit.across,
          vertical: down,
        ),
        child: child,
      );
      return Semantics(
        container: true,
        label: words.spoken ?? EndCopy.cardStayed,
        excludeSemantics: true,
        child: SizedBox(
          width: width,
          height: fit.height,
          child: onPaper
              ? PaperPiece(
                  part: part,
                  id: words.spoken ?? EndCopy.cardStayed,
                  level: true,
                  child: padded,
                )
              : padded,
        ),
      );
    }

    final role = words.role;
    if (role == null) {
      return paper(block(fit.doer), down: SwapFit.quietDown);
    }
    final swap = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: Size(SwapFit.arrows, SwapFit.face.height - 2 * SwapFit.down),
          painter: SwapArrows(ink),
        ),
        const SizedBox(width: SwapFit.apart),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, end) in fit.ends.indexed) ...[
                if (i > 0 && fit.broken)
                  const SizedBox(height: SwapFit.between),
                block(end),
              ],
            ],
          ),
        ),
      ],
    );
    return paper(
      down: SwapFit.down,
      Row(
        children: [
          SizedBox.fromSize(
            size: SwapFit.face,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(skin.shape.radiusTiny),
              child: ArtPicture(
                context.roleArt(role),
                focus: BoardCard.portraitFocus,
              ),
            ),
          ),
          const SizedBox(width: SwapFit.gap),
          Expanded(
            child: fit.beside
                ? Row(
                    children: [
                      block(fit.doer),
                      const SizedBox(width: SwapFit.gap),
                      Flexible(child: swap),
                    ],
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (fit.doer.isNotEmpty) block(fit.doer),
                      if (fit.doer.isNotEmpty && fit.broken)
                        const SizedBox(height: SwapFit.between),
                      swap,
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Two arrows side by side, one up and one down: the two changed places. Cut
/// shapes, filled, as every mark on paper is.
class SwapArrows extends CustomPainter {
  const SwapArrows(this.ink, {this.across = false});

  final Color ink;

  /// One arrow to the right instead: what came next.
  final bool across;

  static const _shaft = 2.0;
  static const _headLong = 6.0;
  static const _headWide = 7.0;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = ink;
    void arrow(Offset from, Offset to) {
      final along = (to - from) / (to - from).distance;
      final side = Offset(-along.dy, along.dx);
      final neck = to - along * _headLong;
      final shaft = side * (_shaft / 2), wide = side * (_headWide / 2);
      canvas.drawPath(
        Path()..addPolygon([
          from + shaft,
          neck + shaft,
          neck + wide,
          to,
          neck - wide,
          neck - shaft,
          from - shaft,
        ], true),
        fill,
      );
    }

    if (across) {
      final y = size.height / 2;
      return arrow(Offset(1, y), Offset(size.width - 1, y));
    }
    final left = size.width / 4, right = size.width * 3 / 4;
    arrow(Offset(left, size.height), Offset(left, 0));
    arrow(Offset(right, 0), Offset(right, size.height));
  }

  @override
  bool shouldRepaint(SwapArrows old) => old.ink != ink || old.across != across;
}
