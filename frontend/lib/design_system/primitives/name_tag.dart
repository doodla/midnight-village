import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'art_picture.dart';
import 'fit_line.dart';
import 'paper_piece.dart';
import 'you_seal.dart';

/// A player's name on a tag of bone paper, set down square and raised: their
/// sigil printed in the paper's ink (the same on every phone and every
/// screen) and their name in the name face, as wide as the name needs;
/// where it is given less room the name is set smaller ([FitLine]), never
/// cut. [gone] (a player who left) tears it and turns it grey
/// (`PaperParts.gonePaper`), the sigil torn off with it, "left" after the
/// name ([CommonCopy.left]). What a seal on the shelf shows when it is
/// tapped (`PendingNames`). It is not a button. Plain, it is the sigil and
/// the name, no paper.
class NameTag extends StatelessWidget {
  const NameTag({
    super.key,
    required this.name,
    required this.token,
    this.gone = false,
  });

  final String name;

  /// The player's sigil; none drawn when this app does not know it.
  final TokenId? token;

  final bool gone;

  /// The tag's least height (it grows with the text).
  static const least = 32.0;

  /// The printed sigil.
  static const sigil = 24.0;

  /// Round the name: over and under it, and between the sigil and it; and
  /// after it, to the paper's torn end.
  static const inset = Space.xs;
  static const end = Space.md;

  /// How wide a tag for [name] is, its name in [style] (the name face) and
  /// "left" in [note] (the caption face), at [scaler].
  static double widthOf(
    String name,
    TextStyle style,
    TextScaler scaler, {
    bool gone = false,
    TextStyle? note,
  }) {
    final words = _across(name, style, scaler);
    final mark = gone
        ? inset + _across(CommonCopy.left, note ?? style, scaler)
        : sigil + inset;
    return (Space.sm + mark + words + end).ceilToDouble();
  }

  static double _across(String text, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// How tall a tag is, its name in [style], at [scaler].
  static double heightOf(TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: ' ', style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final line = painter.height;
    painter.dispose();
    final tall = line + 2 * inset;
    return tall > least ? tall : least;
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final paper = context.dress.isPaper;
    final ink = paper
        ? PaperPiece.inkOf(context, PaperPart.scrap)
        : context.ground.text;
    final style = skin.typography.name.copyWith(color: ink);
    final content = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: heightOf(style, MediaQuery.textScalerOf(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: Space.sm, right: end),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!gone) ...[
              SizedBox.square(
                dimension: sigil,
                child: token == null
                    ? null
                    : ColorFiltered(
                        colorFilter: WaxSeal.printed(ink),
                        child: ClipOval(
                          child: ArtPicture(skin.art.token(token!)),
                        ),
                      ),
              ),
              const SizedBox(width: inset),
            ],
            Flexible(child: FitLine(name, style: style)),
            if (gone) ...[
              const SizedBox(width: inset),
              Text(
                CommonCopy.left,
                style: skin.typography.caption.copyWith(color: ink),
                maxLines: 1,
              ),
            ],
          ],
        ),
      ),
    );
    return Semantics(
      label: name,
      excludeSemantics: true,
      child: paper
          ? PaperPiece(
              part: PaperPart.scrap,
              id: name,
              level: true,
              torn: gone,
              fill: gone ? skin.parts.gonePaper : null,
              lifted: true,
              child: content,
            )
          : content,
    );
  }
}
