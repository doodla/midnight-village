import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../skin/art_set.dart';
import 'standin_art.dart';
import 'standin_layout.dart';

/// The decoded pictures the board's painters draw, each asked for once at the
/// size it is drawn. One the cache holds (`ArtAhead`) is here at once; a late
/// one tells the painters.
class StandinPictures extends ChangeNotifier {
  final _images = <String, ImageInfo>{};
  final _streams = <String, (Object, ImageStream, ImageStreamListener)>{};

  /// What was asked for, for a test to wait on.
  final providers = <ImageProvider>[];

  ui.Image? operator [](ArtImage art) => _images[art.path]?.image;

  void ask(Iterable<(ArtImage, Size)> uses, ImageConfiguration configuration) {
    for (final (art, box) in uses) {
      final width = art.decodeWidth(box, configuration.devicePixelRatio!);
      if (_streams[art.path]?.$1 == width) continue;
      _drop(art.path);
      final provider = art.decodedFor(box, configuration.devicePixelRatio!);
      final listener = ImageStreamListener((image, _) {
        _images.remove(art.path)?.dispose();
        _images[art.path] = image;
        notifyListeners();
      }, onError: (_, _) {});
      providers.add(provider);
      final stream = provider.resolve(configuration);
      _streams[art.path] = (width, stream, listener);
      stream.addListener(listener);
    }
  }

  void _drop(String path) {
    if (_streams.remove(path) case (_, final stream, final listener)?) {
      stream.removeListener(listener);
    }
  }

  @override
  void dispose() {
    _streams.keys.toList().forEach(_drop);
    for (final image in _images.values) {
      image.dispose();
    }
    super.dispose();
  }
}

/// [share] of [image], in its own pixels.
Rect _of(ui.Image image, Rect share) => Rect.fromLTRB(
  share.left * image.width,
  share.top * image.height,
  share.right * image.width,
  share.bottom * image.height,
);

final _picture = Paint()..filterQuality = FilterQuality.medium;

/// The board itself: three slices of one opaque picture, each a plain
/// rectangle on whole device pixels.
class BoardPaint extends CustomPainter {
  const BoardPaint(this.pictures, this.slices) : super(repaint: pictures);

  final StandinPictures pictures;
  final List<BoardSlice> slices;

  static final _plain = Paint()
    ..isAntiAlias = false
    ..filterQuality = FilterQuality.low;

  @override
  void paint(Canvas canvas, Size size) {
    final image = pictures[StandinArt.board];
    if (image == null) return;
    for (final slice in slices) {
      canvas.drawImageRect(image, _of(image, slice.from), slice.to, _plain);
    }
  }

  @override
  bool shouldRepaint(BoardPaint old) => old.slices != slices;
}

final _shadow = Paint()..color = const Color(0x8C000000);

/// A torn slip of paper and its shadow, cut once.
class TornPaper {
  TornPaper(this.size, int seed) : _paper = _torn(size, seed) {
    _shade = _paper.shift(StandinArt.shade);
  }

  final Size size;
  final Path _paper;
  late final Path _shade;

  void paint(Canvas canvas, Color paper, {Color? edge}) {
    canvas
      ..drawPath(_shade, _shadow)
      ..drawPath(_paper, Paint()..color = paper);
    if (edge == null) return;
    canvas.drawPath(
      _paper,
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  static Path _torn(Size size, int seed) {
    final dice = math.Random(seed);
    double bite() => dice.nextDouble() * 2.2;
    const step = 9.0;
    final points = <Offset>[
      for (var x = 0.0; x < size.width; x += step) Offset(x, bite()),
      for (var y = 0.0; y < size.height; y += step)
        Offset(size.width - bite(), y),
      for (var x = size.width; x > 0; x -= step)
        Offset(x, size.height - bite()),
      for (var y = size.height; y > 0; y -= step) Offset(bite(), y),
    ];
    return Path()..addPolygon(points, true);
  }
}

/// Words laid out once and kept with the slip they are written on.
class SlipWords {
  SlipWords(
    String words,
    TextStyle style, {
    this.padding = const EdgeInsets.fromLTRB(8, 3, 8, 5),
    this.lean = 0,
  }) : words = TextPainter(
         text: TextSpan(text: words, style: style),
         textAlign: TextAlign.center,
         textDirection: TextDirection.ltr,
       )..layout() {
    _paper = TornPaper(padding.inflateSize(this.words.size), words.length);
  }

  final TextPainter words;
  final EdgeInsets padding;

  /// How far it hangs askew, in degrees.
  final double lean;
  late final TornPaper _paper;

  Size get size => _paper.size;

  void paint(Canvas canvas, Offset middle, Color paper, {Color? edge}) {
    canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..rotate(lean * math.pi / 180)
      ..translate(-size.width / 2, -size.height / 2);
    _paper.paint(canvas, paper, edge: edge);
    words.paint(canvas, padding.topLeft);
    canvas.restore();
  }

  void dispose() => words.dispose();
}

/// A slip of paper with its words, or with something else drawn on it.
class SlipPaint extends CustomPainter {
  const SlipPaint({this.words, this.torn, required this.paper});

  final SlipWords? words;
  final TornPaper? torn;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    torn?.paint(canvas, paper);
    words?.paint(canvas, size.center(Offset.zero), paper);
  }

  @override
  bool shouldRepaint(SlipPaint old) =>
      old.words != words || old.torn != torn || old.paper != paper;
}

/// One friend's place: their round sign, their name, whole, and the mark of
/// where they are. The round is cut in the sheet, so nothing is clipped here.
class SignPaint extends CustomPainter {
  const SignPaint({
    required this.pictures,
    required this.cell,
    required this.across,
    required this.at,
    required this.name,
    required this.nameAt,
    required this.paper,
    required this.seal,
    required this.sealAt,
    required this.sealAcross,
  }) : super(repaint: pictures);

  final StandinPictures pictures;

  /// Its cell on the sheet; null: a token this app does not know.
  final int? cell;
  final double across;
  final Offset at;
  final SlipWords name;
  final Offset nameAt;
  final Color paper;

  /// The mark's cell; null: none.
  final int? seal;
  final Offset sealAt;
  final double sealAcross;

  @override
  void paint(Canvas canvas, Size size) {
    final sheet = pictures[StandinArt.signs];
    if (cell case final cell?) drawSign(canvas, sheet, cell, at, across);
    name.paint(canvas, nameAt, paper);
    if (seal case final seal?) {
      drawSign(canvas, sheet, seal, sealAt, sealAcross);
    }
  }

  @override
  bool shouldRepaint(SignPaint old) =>
      old.cell != cell ||
      old.across != across ||
      old.at != at ||
      old.name != name ||
      old.nameAt != nameAt ||
      old.paper != paper ||
      old.seal != seal ||
      old.sealAt != sealAt;
}

/// Cell [cell] of the sheet, its disc [across] wide round [at].
void drawSign(
  Canvas canvas,
  ui.Image? sheet,
  int cell,
  Offset at,
  double across,
) {
  if (sheet == null) return;
  canvas.drawImageRect(
    sheet,
    _of(sheet, StandinArt.cellOf(cell)),
    Rect.fromCenter(
      center: at,
      width: across * StandinArt.cell / StandinArt.disc,
      height: across * StandinArt.cell / StandinArt.disc,
    ),
    _picture,
  );
}

/// A role card of the talk as it is drawn.
typedef CardFace = ({ArtImage art, Rect box, TextPainter words, bool red});

/// The talk's role cards, all in one picture.
class CardsPaint extends CustomPainter {
  CardsPaint(
    this.pictures,
    this.cards, {
    required this.paper,
    required this.red,
  }) : super(repaint: pictures);

  final StandinPictures pictures;
  final List<CardFace> cards;
  final Color paper;
  final Color red;

  static const _round = StandinArt.cardRound;
  static const _edge = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (:art, :box, :words, red: isRed) in cards) {
      final sheet = Paint()..color = isRed ? red : paper;
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(box.translate(0, 4), _round),
          _shadow,
        )
        ..drawRRect(RRect.fromRectAndRadius(box, _round), sheet);
      final window = box.deflate(_edge);
      if (pictures[art] case final image?) {
        final whole = Size(image.width.toDouble(), image.height.toDouble());
        final fit = applyBoxFit(BoxFit.cover, whole, window.size);
        canvas.drawImageRect(
          image,
          art.focus.inscribe(fit.source, Offset.zero & whole),
          window,
          _picture,
        );
      }
      final fits = math.min(1.0, (box.width - 6) / words.width);
      final wide = words.width * fits + 6;
      final high = words.height * fits + 2;
      final strip = Rect.fromLTWH(
        box.center.dx - wide / 2,
        box.bottom - high - 1,
        wide,
        high,
      );
      canvas
        ..drawRect(strip, sheet)
        ..save()
        ..translate(strip.left + 3, strip.top + 1)
        ..scale(fits);
      words.paint(canvas, Offset.zero);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(CardsPaint old) => old.cards != cards;
}

/// The vote's middle at rest: the coil on its nail, "No one" on it, and this
/// phone's own sign.
class CoilPaint extends CustomPainter {
  const CoilPaint({
    required this.pictures,
    required this.layout,
    required this.noOne,
    required this.noOneAt,
    required this.paper,
    required this.edge,
    required this.out,
    required this.own,
    required this.ring,
    required this.given,
  }) : super(repaint: pictures);

  final StandinPictures pictures;
  final StandinLayout layout;
  final SlipWords noOne;
  final Offset noOneAt;
  final Color paper;

  /// Round "No one" while it is picked.
  final Color? edge;

  /// The rope runs from the coil, so less of it hangs.
  final bool out;
  final int? own;
  final Color ring;
  final bool given;

  @override
  void paint(Canvas canvas, Size size) {
    if (pictures[StandinArt.hank] case final image?) {
      final left = out ? StandinLayout.hankLeft : 1.0;
      final box = layout.hank;
      canvas.drawImageRect(
        image,
        _of(image, Rect.fromLTRB(0, 0, 1, left)),
        Rect.fromLTWH(box.left, box.top, box.width, box.height * left),
        _picture,
      );
    }
    noOne.paint(canvas, noOneAt, paper, edge: edge);
    final mine = layout.own;
    final sheet = pictures[StandinArt.signs];
    if (own case final own?) {
      drawSign(canvas, sheet, own, mine.center, mine.width);
    }
    canvas.drawCircle(
      mine.center,
      mine.width / 2 + 1,
      Paint()
        ..color = ring
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    if (given) {
      drawSign(
        canvas,
        sheet,
        StandinArt.check,
        mine.topRight + Offset(-mine.width, mine.width) * StandinArt.checkIn,
        layout.seal,
      );
    }
  }

  @override
  bool shouldRepaint(CoilPaint old) =>
      old.layout != layout ||
      old.noOne != noOne ||
      old.paper != paper ||
      old.edge != edge ||
      old.out != out ||
      old.own != own ||
      old.given != given;
}

/// "My night": a slip with this phone's own sign before its words.
class NotePaint extends CustomPainter {
  const NotePaint(
    this.pictures,
    this.words, {
    required this.own,
    required this.paper,
  }) : super(repaint: pictures);

  final StandinPictures pictures;
  final SlipWords words;
  final int? own;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    words.paint(canvas, size.center(Offset.zero), paper);
    final half = size.height / 2;
    if (own case final own?) {
      drawSign(
        canvas,
        pictures[StandinArt.signs],
        own,
        Offset(half, half),
        size.height * 0.68,
      );
    }
  }

  @override
  bool shouldRepaint(NotePaint old) =>
      old.words != words || old.own != own || old.paper != paper;
}
