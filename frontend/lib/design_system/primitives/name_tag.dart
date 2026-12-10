import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import '../skin/skin_type.dart';
import 'art_picture.dart';
import 'fit_line.dart';
import 'paper_piece.dart';
import 'seal_turn.dart';
import 'you_seal.dart';

export 'seal_turn.dart' show SealTurn, TagState;

/// A tag's measures, one for every tag on a screen (`PendingNames`).
enum TagSize {
  /// The name in the name face (16).
  full(
    least: 32,
    sigil: 24,
    yours: 26,
    seal: 28,
    inset: Space.xs,
    end: Space.md,
    gap: Space.xs,
    down: Space.xs,
  ),

  /// The name in the small name face (14, the body floor), the paper, the
  /// sigil, the seal and the gaps between tags closer round it: where a
  /// short phone has no room for every tag at [full].
  small(
    least: 22,
    sigil: 20,
    yours: 22,
    seal: 22,
    inset: Space.hairline,
    end: Space.sm,
    gap: Space.xxs,
    down: Space.xs,
  );

  const TagSize({
    required this.least,
    required this.sigil,
    required this.yours,
    required this.seal,
    required this.inset,
    required this.end,
    required this.gap,
    required this.down,
  });

  /// The tag's least height (it grows with the text).
  final double least;

  /// The printed sigil, and your own seal in its place.
  final double sigil;
  final double yours;

  /// A done player's seal, across.
  final double seal;

  /// Round the name: over and under it, and between the sigil and it; and
  /// after it, to the paper's torn end.
  final double inset;
  final double end;

  /// Between two tags on a line.
  final double gap;

  /// Between two lines of tags: more than [PaperPiece.lift], so a lifted
  /// tag stays clear of the seal over it.
  final double down;

  /// The room a tag keeps beside its name: its width is this and the name's.
  double get apron => Space.sm + yours + inset + end;

  TextStyle styleOf(SkinType type) => switch (this) {
    full => type.name,
    small => type.nameSmall,
  };
}

/// A player as a tag of bone paper, set down square: their sigil printed in
/// the paper's ink (the same on every phone and every screen) and their name
/// in the name face ([size]). Your own tag carries your wax seal ([YouSeal])
/// where the sigil is. Where a stage waits on the table, [state] says where
/// this player is: [TagState.pending] lifts the tag; [TagState.done] folds it
/// into a seal of green wax ([TagSize.seal] across) pressed with their
/// sigil, no paper and no name ([SealTurn]); yours too, your tap's answer,
/// the seal in the middle of your tag's room, which it keeps, so nothing
/// around it moves by whose phone it is. Your own tag is lifted while it
/// waits. [TagState.gone] tears it and turns it grey, the sigil torn off
/// with it, the name kept and "left" after it in the caption face
/// ([CommonCopy.left]) in the sigil's room, so it is as wide as it was. As
/// wide as the name needs; where it is given less room the name is set
/// smaller ([FitLine]), never cut. It is
/// not a button: a tap does nothing. Plain, it is the sigil and the name, no
/// paper.
class NameTag extends StatelessWidget {
  const NameTag({
    super.key,
    required this.name,
    required this.token,
    this.you = false,
    this.state = TagState.plain,
    this.size = TagSize.full,
  });

  final String name;

  /// The player's sigil; none drawn when this app does not know it.
  final TokenId? token;

  /// This phone's own player: the wax seal instead of the sigil.
  final bool you;

  final TagState state;

  final TagSize size;

  /// Whether [state] is the seal alone.
  static bool folded(TagState state) => state == TagState.done;

  /// How wide a tag for [name] is in [state], at [size] (its name in
  /// [style], its face, and "left" in [note], the caption face) and
  /// [scaler]: torn, as wide as named where "left" fits the sigil's room.
  static double widthOf(
    String name,
    TextStyle style,
    TextScaler scaler, {
    TagState state = TagState.plain,
    TagSize size = TagSize.full,
    TextStyle? note,
  }) {
    if (folded(state)) return size.seal;
    final words = _across(name, style, scaler);
    final over = state == TagState.gone
        ? _across(CommonCopy.left, note ?? style, scaler) - size.yours
        : 0.0;
    return (size.apron + words + (over > 0 ? over : 0)).ceilToDouble();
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

  /// How tall a tag is at [size] (its name in [style]) and [scaler].
  static double heightOf(
    TextStyle style,
    TextScaler scaler, {
    TagSize size = TagSize.full,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: ' ', style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final line = painter.height;
    painter.dispose();
    final tall = line + 2 * size.inset;
    return tall > size.least ? tall : size.least;
  }

  @override
  Widget build(BuildContext context) {
    final duration = Motion.within(context, Motion.settle);
    final turn = SealTurn(
      sealed: folded(state),
      token: token,
      size: size.seal,
      child: _tag(context),
    );
    return Semantics(
      label: name,
      excludeSemantics: true,
      child: you
          ? _room(context, turn)
          : duration == Duration.zero
          ? turn
          : AnimatedSize(duration: duration, curve: Motion.curve, child: turn),
    );
  }

  Widget _room(BuildContext context, Widget child) {
    final style = size.styleOf(context.skin.typography);
    final scaler = MediaQuery.textScalerOf(context);
    return SizedBox(
      width: widthOf(name, style, scaler, size: size),
      height: heightOf(style, scaler, size: size),
      child: child,
    );
  }

  Widget _tag(BuildContext context) {
    final skin = context.skin;
    final paper = context.dress.isPaper;
    final ink = paper
        ? PaperPiece.inkOf(context, PaperPart.scrap)
        : context.ground.text;
    final style = size.styleOf(skin.typography).copyWith(color: ink);
    final mark = you
        ? YouSeal(token: token, size: size.yours)
        : SizedBox.square(
            dimension: size.sigil,
            child: token == null
                ? null
                : ColorFiltered(
                    colorFilter: WaxSeal.printed(ink),
                    child: ClipOval(child: ArtPicture(skin.art.token(token!))),
                  ),
          );
    final gone = state == TagState.gone;
    final content = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: heightOf(
          style,
          MediaQuery.textScalerOf(context),
          size: size,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(left: Space.sm, right: size.end),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!gone) ...[
              SizedBox(
                width: size.yours,
                child: Center(child: mark),
              ),
              SizedBox(width: size.inset),
            ],
            Flexible(child: FitLine(name, style: style)),
            if (gone) ...[
              SizedBox(width: size.inset),
              ConstrainedBox(
                constraints: BoxConstraints(minWidth: size.yours),
                child: Text(
                  CommonCopy.left,
                  style: skin.typography.caption.copyWith(color: ink),
                  maxLines: 1,
                ),
              ),
            ],
          ],
        ),
      ),
    );
    return paper
        ? PaperPiece(
            part: PaperPart.scrap,
            id: name,
            level: !gone,
            torn: gone,
            fill: gone ? skin.parts.gonePaper : null,
            lifted: you || state == TagState.pending,
            duration: Motion.within(context, Motion.settle),
            child: content,
          )
        : content;
  }
}
