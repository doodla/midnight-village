import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../faces/face_content.dart';
import '../layout/set_words.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'board_host.dart';
import 'board_pictures.dart';
import 'board_sign.dart';
import 'board_type.dart';
import 'frame_shown.dart';

/// A paper piece at its place: its picture stretched over the box this is
/// given, its shadow round it. It is plain paper while that is not here.
class PieceImage extends StatelessWidget {
  const PieceImage(this.image, {super.key, required this.shape});

  final ui.Image? image;
  final PieceShape shape;

  static const plain = Color(0xFFE8E2D0);

  @override
  Widget build(BuildContext context) => image == null
      ? const ColoredBox(color: plain)
      : CustomSingleChildLayout(
          delegate: _Round(shape),
          child: RawImage(
            image: image,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.medium,
          ),
        );
}

/// The board's own piece [art] in its [shape], built again only when that
/// picture comes.
class BoardPiece extends StatelessWidget {
  const BoardPiece(this.art, {super.key, required this.shape});

  final ArtImage art;
  final PieceShape shape;

  @override
  Widget build(BuildContext context) =>
      PieceImage(BoardHost.picture(context, art), shape: shape);
}

/// The board's picture [art] as it is, built again only when that one changes;
/// nothing while it is not here.
class BoardPicture extends StatelessWidget {
  const BoardPicture(
    this.art, {
    super.key,
    this.side,
    this.fit = BoxFit.contain,
    this.opacity,
  });

  final ArtImage? art;

  /// How wide and high it is; null: as large as its place.
  final double? side;
  final BoxFit fit;
  final Animation<double>? opacity;

  @override
  Widget build(BuildContext context) => RawImage(
    image: switch (art) {
      final art? => BoardHost.picture(context, art),
      null => null,
    },
    width: side,
    height: side,
    fit: fit,
    opacity: opacity,
    filterQuality: FilterQuality.medium,
  );
}

/// The face of the own card, with its picture as the board has it.
class OwnFront extends StatelessWidget {
  const OwnFront(
    this.content,
    this.front,
    this.portrait, {
    super.key,
    required this.over,
  });

  /// [CardFront.over].
  final double over;

  final FaceContent content;
  final ArtImage front;
  final ArtImage portrait;

  @override
  Widget build(BuildContext context) => CardFront(
    content: content,
    paper: PieceImage(
      BoardHost.picture(context, front),
      shape: PieceShape.card,
    ),
    shape: PieceShape.card,
    portrait: BoardHost.picture(context, portrait),
    over: over,
  );
}

/// Pictures the phone takes in now for a movement that comes later: drawn, but
/// too weakly to be seen. They stay in the tree, so nothing goes up twice.
class TakenIn extends StatelessWidget {
  const TakenIn(this.pictures, {super.key});

  final List<ArtImage?> pictures;

  /// The least strength that is drawn at all.
  static const unseen = 1 / 255;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final picture in pictures)
            BoardPicture(
              picture,
              fit: BoxFit.fill,
              opacity: const AlwaysStoppedAnimation(unseen),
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
  final _reader = PictureReader();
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
    final (:image, :later) = await _reader.read(
      art,
      DefaultAssetBundle.of(context),
    );
    _take(art, shape, image);
    if (later != null) _take(art, shape, await later);
  }

  void _take(ArtImage art, PieceShape shape, ui.Image? image) {
    if (image == null) return;
    if (!mounted || _wanted != art.path) return image.dispose();
    final old = _image;
    setState(() {
      _image = image;
      _shape = shape;
    });
    _letGo(old);
  }

  void _letGo(ui.Image? image) {
    if (image != null) unawaited(letGoWhenGone(image.dispose));
  }

  @override
  void dispose() {
    _reader.close();
    _letGo(_image);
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
    required this.over,
  });

  final FaceContent content;

  /// Its blank front, in [shape].
  final PieceImage paper;
  final PieceShape shape;
  final ui.Image? portrait;

  /// The size of the title over the board: the role's name is larger.
  final double over;

  static const _larger = 1.16;

  /// The part of its size the role's name keeps where the card is too small
  /// for its words.
  static const _nameLeast = 0.7;

  /// The part of the portrait that is shown: a square one with the whole of
  /// what the role holds, the Seer's lantern as well.
  static const _share = 0.76;
  static const _seen = Alignment(0, 0.17);

  static const _round = EdgeInsets.symmetric(
    horizontal: Space.sm,
    vertical: Space.xs,
  );

  /// How much of the card's height its words may take as they grow with the
  /// phone's text size; at their own size they may take it all.
  static const _most = 0.8;

  /// [written] as large as the phone's text size asks, or as large under that
  /// as [room] holds whole; the role's name gives way before its words do. The
  /// portrait has what they leave.
  static TextSpan _fitting(
    BuildContext context,
    TextSpan Function(double scale, double named) written,
    Size room,
  ) {
    bool fits(double scale, double named, [double most = 1]) {
      final set = SetWords(
        written(scale, named),
        scaler: TextScaler.noScaling,
        direction: TextDirection.ltr,
      ).sizeIn(room.width - _round.horizontal);
      return set.height + _round.vertical <= room.height * most;
    }

    double largest(double least, double asked, bool Function(double) fits) {
      if (asked <= least || fits(asked)) return asked;
      var (low, high) = (least, asked);
      while (high - low > 0.02) {
        final middle = (low + high) / 2;
        fits(middle) ? low = middle : high = middle;
      }
      return low;
    }

    final asked = MediaQuery.textScalerOf(context).scale(1);
    final scale = largest(1, asked, (scale) => fits(scale, 1, _most));
    final named = largest(_nameLeast, 1, (named) => fits(scale, named));
    return written(scale, named);
  }

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final first = content.pages.first;
    final name = first.name;
    final told = [
      if (first.steps case final card?)
        if (card.told case final team?) team else ...card.text.night.lines
      else
        ...first.lines,
      for (final page in content.pages.skip(1)) ...page.lines,
    ];
    TextStyle named(double size) =>
        type.headline.sized(size, color: BoardPaper.ink);
    TextSpan written(double scale, double share, double width) {
      final body = type.body.sized(
        type.body.fontSize! * scale,
        color: BoardPaper.ink,
      );
      final size = name == null
          ? over
          : math.min(
              over * _larger * share,
              (width - _round.horizontal - 1) / wideIn(name, named),
            );
      return TextSpan(
        style: named(size),
        children: [
          if (name != null) TextSpan(text: name),
          for (final (i, line) in told.indexed)
            TextSpan(
              text: i == 0 && name == null ? line : '\n$line',
              style: body,
            ),
        ],
      );
    }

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
            paper,
            Padding(
              padding: EdgeInsets.all(4 * unit),
              child: Column(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: Space.xs),
                      child: FittedBox(
                        child: ClipRect(
                          child: Align(
                            alignment: _seen,
                            heightFactor: _share,
                            child: RawImage(
                              image: portrait,
                              filterQuality: FilterQuality.medium,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: inside.height),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Container(
                        width: inside.width,
                        padding: _round,
                        child: Text.rich(
                          _fitting(
                            context,
                            (scale, share) =>
                                written(scale, share, inside.width),
                            inside,
                          ),
                          textAlign: TextAlign.center,
                          textScaler: TextScaler.noScaling,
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
