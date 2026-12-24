import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import 'ready_pictures.dart';

/// A [ReadyPicture] at rest: the picture of a thing whose box this is, its
/// shadow round it.
class ReadyImage extends StatelessWidget {
  const ReadyImage(this.picture, {super.key, this.width, this.opacity});

  final ReadyPicture picture;

  /// How wide the thing is drawn; null: as wide as it was made.
  final double? width;
  final Animation<double>? opacity;

  @override
  Widget build(BuildContext context) {
    final by = (width ?? picture.size.width) / picture.size.width;
    final whole = Size(
      picture.size.width + 2 * picture.margin,
      picture.size.height + 2 * picture.margin,
    );
    return SizedBox(
      width: picture.size.width * by,
      height: picture.size.height * by,
      child: OverflowBox(
        maxWidth: double.infinity,
        maxHeight: double.infinity,
        child: RawImage(
          image: picture.image,
          width: whole.width * by,
          height: whole.height * by,
          fit: BoxFit.fill,
          opacity: opacity,
          filterQuality: FilterQuality.medium,
        ),
      ),
    );
  }
}

/// A card on its way from the board to its player's hand and back: [open] is 0
/// where it hangs at [rest], tilted, face down, and 1 where it is held up at
/// [hand], straight, its face to the player. It is moved and turned as a
/// picture; nothing is built or laid out again. It owns no clock of its own.
class HandCard extends StatelessWidget {
  const HandCard({
    super.key,
    required this.open,
    required this.back,
    required this.face,
    required this.rest,
    required this.hand,
    required this.tilt,
  });

  final Animation<double> open;

  /// Both sides, made at the size of [hand].
  final ReadyPicture back;
  final ReadyPicture face;

  /// In the coordinates of the box this fills.
  final Rect rest;
  final Rect hand;
  final double tilt;

  /// The whole way there. The turn is done a little before the card arrives.
  static const way = Duration(milliseconds: 700);
  static const _turns = Interval(0, 0.64, curve: Curves.easeInOut);
  static const _moves = Cubic(0.45, 0, 0.2, 1);

  /// Whether the face is towards the player at [open].
  static bool shows(double open) => _turns.transform(open) >= 0.5;

  @override
  Widget build(BuildContext context) => Flow(
    delegate: _Way(this),
    clipBehavior: Clip.none,
    children: [ReadyImage(back), ReadyImage(face)],
  );
}

class _Way extends FlowDelegate {
  _Way(this.card) : super(repaint: card.open);

  final HandCard card;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(card.hand.size);

  @override
  void paintChildren(FlowPaintingContext context) {
    final open = card.open.value;
    final moved = HandCard._moves.transform(open);
    final turned = HandCard._turns.transform(open);
    final shown = HandCard.shows(open);
    final at = Offset.lerp(card.rest.center, card.hand.center, moved)!;
    final small = card.rest.width / card.hand.width;
    final scale = small + (1 - small) * moved;
    final angle = math.pi * (shown ? turned - 1 : turned);
    context.paintChild(
      shown ? 1 : 0,
      transform: Matrix4.translationValues(at.dx, at.dy, 0)
        ..rotateZ(card.tilt * (1 - moved))
        ..multiply(
          Matrix4.identity()
            ..setEntry(3, 2, 1 / Sizes.eye)
            ..rotateY(angle),
        )
        ..scaleByDouble(scale, scale, 1, 1)
        ..translateByDouble(-card.hand.width / 2, -card.hand.height / 2, 0, 1),
    );
  }

  @override
  bool shouldRepaint(_Way old) =>
      old.card.open != card.open ||
      old.card.rest != card.rest ||
      old.card.hand != card.hand ||
      old.card.tilt != card.tilt;

  @override
  bool shouldRelayout(_Way old) => old.card.hand.size != card.hand.size;
}
