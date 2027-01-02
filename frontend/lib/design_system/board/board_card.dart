import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../faces/face_content.dart';
import '../faces/held_face.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'board_host.dart';
import 'board_pictures.dart';
import 'frame_shown.dart';

/// How far a card steps back into the dark, in its own paint: no layer.
enum Shade {
  none(null),

  /// A tap would pick it instead of what is picked.
  instead(Color(0xFFA3A5B8)),

  /// A tap does nothing.
  shut(Color(0xFF5A5C70));

  const Shade(this.ink);

  final Color? ink;
}

/// A paper piece at its place: its picture stretched over the box this is
/// given, its shadow round it. It is plain paper while that is not here.
class PieceImage extends StatelessWidget {
  const PieceImage(
    this.image, {
    super.key,
    required this.shape,
    this.shade = Shade.none,
  });

  final ui.Image? image;
  final PieceShape shape;

  final Shade shade;

  static const plain = Color(0xFFE8E2D0);

  @override
  Widget build(BuildContext context) => image == null
      ? ColoredBox(color: shade.ink ?? plain)
      : CustomSingleChildLayout(
          delegate: _Round(shape),
          child: RawImage(
            image: image,
            fit: BoxFit.fill,
            color: shade.ink,
            colorBlendMode: BlendMode.modulate,
            filterQuality: FilterQuality.medium,
          ),
        );
}

/// The board's own piece [art] in its [shape], built again only when that
/// picture comes.
class BoardPiece extends StatelessWidget {
  const BoardPiece(
    this.art, {
    super.key,
    required this.shape,
    this.shade = Shade.none,
  });

  final ArtImage art;
  final PieceShape shape;

  final Shade shade;

  @override
  Widget build(BuildContext context) =>
      PieceImage(BoardHost.picture(context, art), shape: shape, shade: shade);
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

/// The face of the own card: everything today's night tells on it, on the torn
/// paper of every secret, its words as much larger as the card is wider.
class OwnFront extends StatelessWidget {
  const OwnFront(this.content, {super.key, this.larger = 1, this.slide});

  final FaceContent content;

  /// [HeldFace.larger].
  final double larger;

  /// Slides a card that is taller than its place.
  final ScrollController? slide;

  @override
  Widget build(BuildContext context) => HeldFace(
    content: content,
    page: 0,
    fill: true,
    larger: larger,
    bare: true,
    slide: slide,
  );
}

/// Pictures the phone takes in now for a movement that comes later: drawn, but
/// too weakly to be seen. They stay here, so nothing goes up twice. One that
/// comes is painted, and nothing is built.
class TakenIn extends StatefulWidget {
  const TakenIn(this.pictures, {super.key});

  /// Each with the box it will be decoded for.
  final List<(ArtImage, Size)> pictures;

  /// The least strength that is drawn at all.
  static const unseen = 1 / 255;

  @override
  State<TakenIn> createState() => _TakenInState();
}

class _TakenInState extends State<TakenIn> {
  final _in = ValueNotifier(const <ImageInfo>[]);
  final _asked = <ImageStream>[];
  late final _hears = ImageStreamListener(
    (image, _) => _in.value = [..._in.value, image],
    // The card asks for it again when it is opened.
    onError: (_, _) {},
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ask();
  }

  @override
  void didUpdateWidget(TakenIn old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.pictures, widget.pictures)) _ask();
  }

  void _ask() {
    _letGo();
    final how = createLocalImageConfiguration(context);
    final ratio = how.devicePixelRatio ?? 1;
    for (final (picture, box) in widget.pictures) {
      _asked.add(
        picture.decodedFor(box, ratio).resolve(how)..addListener(_hears),
      );
    }
  }

  void _letGo() {
    for (final stream in _asked) {
      stream.removeListener(_hears);
    }
    _asked.clear();
    final had = _in.value;
    _in.value = const [];
    for (final image in had) {
      image.dispose();
    }
  }

  @override
  void dispose() {
    _letGo();
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(painter: _Unseen(_in)));
}

class _Unseen extends CustomPainter {
  _Unseen(this.pictures) : super(repaint: pictures);

  final ValueListenable<List<ImageInfo>> pictures;

  static final _paint = Paint()
    ..color = const Color.from(alpha: TakenIn.unseen, red: 0, green: 0, blue: 0)
    ..filterQuality = FilterQuality.medium;

  @override
  void paint(Canvas canvas, Size size) {
    for (final ImageInfo(:image) in pictures.value) {
      canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        Offset.zero & size,
        _paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Unseen old) => old.pictures != pictures;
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
    required this.sheet,
    required this.face,
    required this.sign,
    required this.signAt,
    required this.rest,
    required this.hand,
    required this.tilt,
  });

  final Animation<double> open;
  final Widget back;

  /// The face's paper: blank, and there before the card is opened, so it is
  /// made in a still moment. While the card hangs it lies hidden under it.
  final Widget sheet;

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
    children: [
      back,
      sign,
      Stack(fit: StackFit.expand, children: [sheet, ?face]),
    ],
  );
}

class _Way extends FlowDelegate {
  _Way(this.card) : super(repaint: card.open);

  /// Under the back the paper is this much smaller: none of it looks out.
  static const _under = 0.9;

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
    final shown = HandCard.shows(open) && card.face != null;
    final at = Offset.lerp(card.rest.center, card.hand.center, moved)!;
    double grown(double from) => from + (1 - from) * moved;
    final wide = grown(card.rest.width / card.hand.width);
    final high = grown(card.rest.height / card.hand.height);
    final angle = math.pi * (shown ? turned - 1 : turned);
    Matrix4 way(double size) => Matrix4.translationValues(at.dx, at.dy, 0)
      ..rotateZ(card.tilt * (1 - moved))
      ..multiply(
        Matrix4.identity()
          ..setEntry(3, 2, 1 / Sizes.eye)
          ..rotateY(angle),
      )
      ..scaleByDouble(wide * size, high * size, 1, 1)
      ..translateByDouble(-card.hand.width / 2, -card.hand.height / 2, 0, 1);
    if (open == 0) context.paintChild(2, transform: way(_under));
    context.paintChild(shown ? 2 : 0, transform: way(1));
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
