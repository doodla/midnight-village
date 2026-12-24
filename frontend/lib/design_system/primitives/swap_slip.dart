import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../models/swap_words.dart';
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
    final ink = PaperPiece.inkOf(context, part);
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
    Widget paper(Widget child, {required double down}) => Semantics(
      container: true,
      label: words.spoken ?? EndCopy.cardStayed,
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        height: fit.height,
        child: PaperPiece(
          part: part,
          id: words.spoken ?? EndCopy.cardStayed,
          level: true,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: SwapFit.across,
              vertical: down,
            ),
            child: child,
          ),
        ),
      ),
    );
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

/// Two arrows side by side, one up and one down: the two changed places.
class SwapArrows extends CustomPainter {
  const SwapArrows(this.ink, {this.across = false});

  final Color ink;

  /// One arrow to the right instead: what came next.
  final bool across;

  static const _stroke = 1.8;
  static const _head = 3.6;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void arrow(Offset from, Offset to) {
      final along = (to - from) / (to - from).distance;
      final side = Offset(-along.dy, along.dx);
      final path = Path()
        ..moveTo(from.dx, from.dy)
        ..lineTo(to.dx, to.dy);
      for (final s in [side, -side]) {
        final barb = to - along * _head + s * _head;
        path
          ..moveTo(to.dx, to.dy)
          ..lineTo(barb.dx, barb.dy);
      }
      canvas.drawPath(path, pen);
    }

    if (across) {
      final y = size.height / 2;
      return arrow(Offset(_stroke, y), Offset(size.width - _stroke, y));
    }
    final left = size.width / 4, right = size.width * 3 / 4;
    arrow(Offset(left, size.height - _stroke), Offset(left, _stroke));
    arrow(Offset(right, _stroke), Offset(right, size.height - _stroke));
  }

  @override
  bool shouldRepaint(SwapArrows old) => old.ink != ink || old.across != across;
}
