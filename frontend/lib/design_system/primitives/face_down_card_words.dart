part of 'face_down_card.dart';

/// Whose card it is: the owner's name under the token, and the token that
/// stands for a card too small to draw.
mixin _FaceDownCardWords on State<FaceDownCard> {
  /// The owner's token [width] wide, with a pick's mark on it.
  Widget _sign(BuildContext context, TokenId? owner, double width) =>
      PaperMarkCorner(
        shown: widget.selected,
        child: SizedBox.square(
          dimension: width,
          child: FittedBox(
            child: PlayerToken(
              owner,
              size: TokenSize.card,
              ringColor: widget.selected ? context.ground.selection : null,
            ),
          ),
        ),
      );

  /// The owner's name under the token.
  Widget _name(BuildContext context, String name) =>
      widget.youName && context.dress.isPaper
      // "You" is the table's own tag: the tag face, on a plate in the tag's ink.
      ? TextBacking(
          id: name,
          child: FitWords(
            name,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: context.skin.typography.tag.copyWith(
              fontSize: widget.nameSize,
              height: 1,
              color: TextBacking.inkOf(context),
            ),
          ),
        )
      // A player's name over the board is the quiet tag (navy paper, bone
      // words: it never outshouts the dark cards), its plate reaching only a
      // little past the words so neighbours keep a gap (`nameBleed`).
      : TextBacking(
          id: name,
          part: PaperPart.nameTag,
          bleed: const Offset(FaceDownCard.nameBleed, FaceDownCard.nameBleedUp),
          child: FitWords(
            name,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: context.skin.typography.nameSmall.copyWith(
              fontSize: widget.nameSize,
              color: TextBacking.inkOf(context, part: PaperPart.nameTag),
            ),
          ),
        );
}
