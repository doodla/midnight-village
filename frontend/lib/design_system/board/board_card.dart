import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../faces/face_content.dart';
import '../layout/space.dart';
import '../skin/skin.dart';
import 'board_pictures.dart';
import 'board_sign.dart';

/// A paper piece at its place: its picture stretched over the box this is
/// given, its shadow round it.
class PieceImage extends StatelessWidget {
  const PieceImage(this.image, {super.key, required this.shape, this.opacity});

  final ui.Image? image;
  final PieceShape shape;
  final Animation<double>? opacity;

  @override
  Widget build(BuildContext context) => CustomSingleChildLayout(
    delegate: _Round(shape),
    child: RawImage(
      image: image,
      fit: BoxFit.fill,
      opacity: opacity,
      filterQuality: FilterQuality.medium,
    ),
  );
}

/// Pictures the phone takes in now for a movement that comes later: drawn, but
/// too weakly to be seen. They stay in the tree, so nothing goes up twice.
class TakenIn extends StatelessWidget {
  const TakenIn(this.pictures, {super.key});

  final List<ui.Image?> pictures;

  /// The least strength that is drawn at all.
  static const unseen = 1 / 255;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final picture in pictures)
            RawImage(
              image: picture,
              fit: BoxFit.fill,
              opacity: const AlwaysStoppedAnimation(unseen),
              filterQuality: FilterQuality.medium,
            ),
        ],
      ),
    ),
  );
}

/// The picture's box round the piece's: larger by its margin, as stretched.
class _Round extends SingleChildLayoutDelegate {
  const _Round(this.shape);

  final PieceShape shape;

  Offset _margin(Size box) => Offset(
    box.width * shape.margin / shape.size.width,
    box.height * shape.margin / shape.size.height,
  );

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final box = constraints.biggest;
    final round = _margin(box);
    return BoxConstraints.tight(
      Size(box.width + 2 * round.dx, box.height + 2 * round.dy),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) => -_margin(size);

  @override
  bool shouldRelayout(_Round old) => old.shape != shape;
}

/// A piece read by itself, for a sign that is not one of a board's many.
class PieceAsset extends StatefulWidget {
  const PieceAsset({super.key, required this.shape, required this.name});

  final PieceShape shape;
  final String name;

  @override
  State<PieceAsset> createState() => _PieceAssetState();
}

class _PieceAssetState extends State<PieceAsset> {
  ui.Image? _image;
  PieceShape? _shape;
  String? _wanted;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _read();
  }

  @override
  void didUpdateWidget(PieceAsset old) {
    super.didUpdateWidget(old);
    _read();
  }

  Future<void> _read() async {
    final shape = widget.shape;
    final art = shape.art(context.skin.art, widget.name);
    if (_wanted == art.path) return;
    _wanted = art.path;
    final image = await readPicture(
      art,
      createLocalImageConfiguration(context),
    );
    if (!mounted || _wanted != art.path) return image?.dispose();
    final old = _image;
    setState(() {
      _image = image;
      _shape = shape;
    });
    old?.dispose();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      PieceImage(_image, shape: _shape ?? widget.shape);
}

/// The front of the viewer's own card: the portrait, and under it on paper the
/// role's name and what the card tells them now. In the tree only while the
/// card is open.
class CardFront extends StatelessWidget {
  const CardFront({
    super.key,
    required this.content,
    required this.paper,
    required this.shape,
    required this.portrait,
    required this.focus,
  });

  final FaceContent content;
  final ui.Image paper;
  final PieceShape shape;
  final ui.Image? portrait;
  final Alignment focus;

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final first = content.pages.first;
    final name = first.name ?? first.told?.heading;
    final told = [
      ?first.now,
      if (first.told case final team?) team.spokenOnYou,
      ?first.mates?.spoken,
      ...first.notes,
      for (final page in content.pages.skip(1)) ...page.lines,
    ];
    return LayoutBuilder(
      builder: (context, room) {
        final unit = room.maxWidth / shape.size.width;
        final inside = Size(
          room.maxWidth - 8 * unit,
          room.maxHeight - 8 * unit,
        );
        return Stack(
          clipBehavior: Clip.none,
          fit: StackFit.expand,
          children: [
            PieceImage(paper, shape: shape),
            Padding(
              padding: EdgeInsets.all(4 * unit),
              child: Column(
                children: [
                  Expanded(
                    child: RawImage(
                      image: portrait,
                      width: inside.width,
                      fit: BoxFit.cover,
                      alignment: focus,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: inside.height * 0.55,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Container(
                        width: inside.width,
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.sm,
                          vertical: Space.xs,
                        ),
                        child: Text.rich(
                          TextSpan(
                            style: type.headline.copyWith(
                              color: BoardPaper.ink,
                            ),
                            children: [
                              if (name != null) TextSpan(text: name),
                              for (final (i, line) in told.indexed)
                                TextSpan(
                                  text: i == 0 && name == null
                                      ? line
                                      : '\n$line',
                                  style: type.body.copyWith(
                                    color: BoardPaper.ink,
                                  ),
                                ),
                            ],
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A card on its way from the board to its player's hand and back: [open] is 0
/// where it hangs at [rest], tilted, face down, and 1 where it is held up at
/// [hand], straight, its face to the player. Both sides are laid out once at
/// the size of [hand] and moved and turned as they are; nothing is built or
/// laid out again on the way. It owns no clock of its own.
class HandCard extends StatelessWidget {
  const HandCard({
    super.key,
    required this.open,
    required this.back,
    required this.face,
    required this.sign,
    required this.signAt,
    required this.rest,
    required this.hand,
    required this.tilt,
  });

  final Animation<double> open;
  final Widget back;

  /// Null while the card is away: the face is nowhere then.
  final Widget? face;

  /// The name sign: over the card's foot while it hangs, under it once the
  /// card comes forward.
  final Widget sign;

  /// In the coordinates of the box this fills.
  final Rect signAt;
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
    children: [back, sign, ?face],
  );
}

class _Way extends FlowDelegate {
  _Way(this.card) : super(repaint: card.open);

  final HandCard card;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(i == 1 ? card.signAt.size : card.hand.size);

  @override
  void paintChildren(FlowPaintingContext context) {
    final sign = Matrix4.translationValues(
      card.signAt.left,
      card.signAt.top,
      0,
    );
    if (card.open.value > 0) context.paintChild(1, transform: sign);
    final open = card.open.value;
    final moved = HandCard._moves.transform(open);
    final turned = HandCard._turns.transform(open);
    final shown = HandCard.shows(open) && context.childCount > 2;
    final at = Offset.lerp(card.rest.center, card.hand.center, moved)!;
    final small = card.rest.width / card.hand.width;
    final scale = small + (1 - small) * moved;
    final angle = math.pi * (shown ? turned - 1 : turned);
    context.paintChild(
      shown ? 2 : 0,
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
    if (card.open.value == 0) context.paintChild(1, transform: sign);
  }

  @override
  bool shouldRepaint(_Way old) =>
      old.card.open != card.open ||
      old.card.rest != card.rest ||
      old.card.hand != card.hand ||
      old.card.signAt != card.signAt ||
      old.card.tilt != card.tilt;

  @override
  bool shouldRelayout(_Way old) =>
      old.card.hand.size != card.hand.size ||
      old.card.signAt.size != card.signAt.size;
}
