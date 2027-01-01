part of 'face_down_card.dart';

/// The hero's paper, casting [paper] of its slab; under a hold's finger
/// (04: the press `PaperFlip` hands its back, [PressScope]) it sinks toward
/// its shadow, which tightens, from the frame the finger lands, by paint
/// alone ([FaceDownCard.heroPressKeep]), and gives it back as the card turns.
Widget _heroPaper(
  BuildContext context,
  Decoration Function(Elevation) paper,
  Widget child,
) {
  final slab = context.ground.elevation.heroSlab;
  final press = PressScope.maybeOf(context);
  if (press == null) return DecoratedBox(decoration: paper(slab), child: child);
  const keep = FaceDownCard.heroPressKeep;
  return PressSink(
    press: press,
    by: slab.travel(keep),
    child: PressDecoration(
      press: press,
      rest: paper(slab),
      down: paper(slab.pressed(keep)),
      duration: Duration.zero,
      // No layer of its own: the hold's `Pressable` is the one press layer.
      child: child,
    ),
  );
}

/// The face-down hero card and its pressable frame.
mixin _HeroBack on State<FaceDownCard> {
  /// The one card a screen is about: the back in a paper frame, lifted, with
  /// the hold ring on it while the hold is taught (04). Given a height too
  /// short for the back at [width] ([FaceDownCard.cardHeight]), the frame narrows round
  /// the back, its margin with it, so it stays a card and not a picture on
  /// a wide sheet; centred in the card's room, which keeps its size.
  Widget _hero(BuildContext context, double width) {
    final framed = _framedWidth(context, width);
    if (framed >= width) return _heroAt(context, width);
    final card = Center(
      child: SizedBox(width: framed, child: _heroAt(context, framed)),
    );
    if (widget.hold != true) return card;
    final window = MediaQuery.sizeOf(context);
    if (window.width <= window.height) return card;
    final start = (width + framed) / 2 + Space.lg;
    final word = HoldCue.beside(
      context,
      HoldCue.maxSize * (framed / widget.size.mock.width),
      Size(width - start - Space.sm, widget.cardHeight! - 2 * Space.xxs),
    );
    if (word == null) return card;
    return Stack(
      alignment: Alignment.center,
      children: [
        card,
        PositionedDirectional(start: start, child: word),
      ],
    );
  }

  /// The frame's width round the whole back in a card [width] wide and
  /// [FaceDownCard.cardHeight] tall, its margin a share of its own width as in the mock.
  double _framedWidth(BuildContext context, double width) {
    final height = widget.cardHeight;
    if (height == null) return width;
    final margin = 2 * Space.smPlus / widget.size.mock.width;
    final aspect = context.cardBack.pixels.aspectRatio;
    return math.min(width, height / ((1 - margin) / aspect + margin));
  }

  Widget _heroAt(BuildContext context, double width) {
    final skin = context.skin;
    final ground = context.ground;
    final scale = width / widget.size.mock.width;
    if (context.dress.isPaper) {
      // A deckled paper card like the face's, the back laid on it in paper
      // layers.
      return _heroPaper(
        context,
        (elevation) => deckledPaper(
          context,
          fill: ground.paper,
          id: #heroBack,
          elevation: elevation,
          depth: skin.parts.pinnedDepth,
          step: skin.parts.pinnedStep,
          edgeLine: false,
          side: BorderSide.none,
        ),
        Padding(
          padding: EdgeInsets.all(Space.smPlus * scale),
          child: _wholeBack(
            context,
            CardBackPaper(
              id: #hero,
              elevation: ground.elevation.badge,
              over: widget.hold == null
                  ? null
                  : Center(
                      child: HoldCue(
                        teaching: widget.hold!,
                        size: HoldCue.maxSize * scale,
                      ),
                    ),
            ),
          ),
        ),
      );
    }
    return _heroPaper(
      context,
      (elevation) => cutPaper(
        context,
        fill: ground.paper,
        radius: BorderRadius.circular(skin.shape.radius),
        elevation: elevation,
      ),
      Padding(
        padding: EdgeInsets.all(Space.smPlus * scale),
        child: _wholeBack(
          context,
          Stack(
            fit: StackFit.expand,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(skin.shape.radiusTiny),
                child: ArtPicture(context.cardBack),
              ),
              if (widget.hold case final teaching?)
                Center(
                  child: HoldCue(
                    teaching: teaching,
                    size: HoldCue.maxSize * scale,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The back picture in a hero card given its own height ([FaceDownCard.cardHeight]):
  /// whole, in its own shape, as large as the paper allows, centred (the
  /// paper equal on both sides). In the mock's 3 by 4 card it fills it. The
  /// back is where a card carried off this one takes off (`CardFlight`).
  Widget _wholeBack(BuildContext context, Widget back) {
    final picture = CardFlightPicture(child: back);
    return widget.cardHeight == null
        ? picture
        : Center(
            child: AspectRatio(
              aspectRatio: context.cardBack.pixels.aspectRatio,
              child: picture,
            ),
          );
  }
}
