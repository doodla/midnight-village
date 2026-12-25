import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../skin/art_set.dart';
import 'board_pictures.dart';

/// The pictures only the evening's end has beside the board's own pieces
/// (`assets/skins/shadow_paper/board/`).
enum BoardEndPiece {
  /// A row of rope, and under it the same row's soft shadow.
  rope('rope', Size(1024, 124)),
  hank('hank', Size(186, 717)),
  bannerPlain('banner_plain', Size(1460, 477)),
  sprig('sprig', Size(111, 124));

  const BoardEndPiece(this.file, this.pixels);

  final String file;
  final Size pixels;

  ArtImage art(ArtSet art) =>
      ArtImage('${art.folder}/board/$file.webp', pixels: pixels);
}

/// The colours of the end's papers. Light words on [wine] and on [blue], and
/// the banner's on its red paper, are 7:1 or more.
abstract final class BoardEndPaper {
  /// The dead friends' and the Werewolves' side's red, and what makes a bone
  /// paper of the board that red.
  static const wine = Color(0xFF8C281F);
  static const wineTint = Color(0xFF992D26);
  static const blue = Color(0xFF1C1E4A);
  static const onDark = Color(0xFFF6ECD8);
  static const onRedBanner = Color(0xFFFFFCF5);
  static const line = Color(0xFFECE4D0);
  static const ring = Color(0x88ECE4D0);

  /// What makes the amber paper its own shaded edge.
  static const edgeTint = Color(0xFFB9A8C0);
}

/// A paper piece of the board, its shadow round its box, in its own colour or
/// turned to [tint]. One picture drawn once: nothing here is a layer.
class TintedPiece extends StatelessWidget {
  const TintedPiece(this.image, {super.key, required this.shape, this.tint});

  final ui.Image? image;
  final PieceShape shape;
  final Color? tint;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _PiecePainter(image, shape, tint));
}

class _PiecePainter extends CustomPainter {
  const _PiecePainter(this.image, this.shape, this.tint);

  final ui.Image? image;
  final PieceShape shape;
  final Color? tint;

  @override
  void paint(Canvas canvas, Size size) {
    final image = this.image;
    if (image == null || size.isEmpty) return;
    final across = size.width * shape.margin / shape.size.width;
    final down = size.height * shape.margin / shape.size.height;
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTRB(-across, -down, size.width + across, size.height + down),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = switch (tint) {
          final tint? => ColorFilter.mode(tint, BlendMode.modulate),
          null => null,
        },
    );
  }

  @override
  bool shouldRepaint(_PiecePainter old) =>
      old.image != image || old.shape != shape || old.tint != tint;
}

/// The banner's paper: its ends as they are, its middle stretched. [scale] is
/// the points of one of the picture's pixels, [slice] the middle in pixels.
class BannerPaper extends StatelessWidget {
  const BannerPaper(
    this.image, {
    super.key,
    required this.scale,
    required this.slice,
  });

  final ui.Image? image;
  final double scale;
  final Rect slice;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _BannerPainter(image, scale, slice));
}

class _BannerPainter extends CustomPainter {
  const _BannerPainter(this.image, this.scale, this.slice);

  final ui.Image? image;
  final double scale;
  final Rect slice;

  @override
  void paint(Canvas canvas, Size size) {
    final image = this.image;
    if (image == null) return;
    canvas
      ..scale(scale)
      ..drawImageNine(
        image,
        slice,
        Offset.zero & size / scale,
        Paint()..filterQuality = FilterQuality.medium,
      );
  }

  @override
  bool shouldRepaint(_BannerPainter old) =>
      old.image != image || old.scale != scale || old.slice != slice;
}

/// Rope along a way of straight pieces, [thick], its shadow first. It is cut
/// from one ready strip ([BoardEndPiece.rope]): [row] pixels of rope over
/// [shadeRow] of shadow; [from] is where in it this rope begins.
class RopePainter extends CustomPainter {
  const RopePainter(
    this.image, {
    required this.thick,
    required this.row,
    required this.shadeRow,
    required this.shade,
    this.from = 0,
    this.corner,
  });

  final ui.Image? image;
  final double thick;
  final double row;
  final double shadeRow;

  /// How far the shadow falls.
  final Offset shade;
  final double from;

  /// Round the box, its corners cut by this much; null: down its middle.
  final double? corner;

  List<(Offset, Offset)> _ways(Size size) {
    final cut = corner;
    if (cut == null) {
      return [(Offset(size.width / 2, 0), Offset(size.width / 2, size.height))];
    }
    final (w, h, near) = (size.width, size.height, cut * 0.3);
    final points = [
      Offset(cut, 0),
      Offset(w - cut, 0),
      Offset(w - near, near),
      Offset(w, cut),
      Offset(w, h - cut),
      Offset(w - near, h - near),
      Offset(w - cut, h),
      Offset(cut, h),
      Offset(near, h - near),
      Offset(0, h - cut),
      Offset(0, cut),
      Offset(near, near),
    ];
    return [
      for (var i = 0; i < points.length; i++)
        (points[i], points[(i + 1) % points.length]),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final image = this.image;
    if (image == null || size.isEmpty && corner != null) return;
    final ways = _ways(size);
    final paint = Paint()..filterQuality = FilterQuality.medium;
    final pixels = row / thick;
    final soft = (shadeRow - row) / 2;
    for (final shadow in [true, false]) {
      var gone = from;
      for (final (a, b) in ways) {
        final way = b - a;
        // A little into the next piece, so no gap shows at a bend.
        final length = way.distance + (corner == null ? 0 : thick * 0.12);
        final long = math.min(length * pixels, image.width - 4.0);
        final at = gone % math.max(1, image.width - long - 4);
        gone += long;
        canvas.save();
        final start = shadow ? a + shade : a;
        canvas
          ..translate(start.dx, start.dy)
          ..rotate(way.direction)
          ..drawImageRect(
            image,
            shadow
                ? Rect.fromLTWH(at, row, long, shadeRow)
                : Rect.fromLTWH(at, 0, long, row),
            shadow
                ? Rect.fromLTWH(
                    0,
                    -thick / 2 - soft / pixels,
                    length,
                    shadeRow / pixels,
                  )
                : Rect.fromLTWH(0, -thick / 2, length, thick),
            paint,
          )
          ..restore();
      }
    }
  }

  @override
  bool shouldRepaint(RopePainter old) =>
      old.image != image ||
      old.thick != thick ||
      old.from != from ||
      old.shade != shade ||
      old.corner != corner;
}

/// The hole a shot tore through a card: its cracks, the paper bent open, the
/// dark behind.
class TornHole extends StatelessWidget {
  const TornHole({super.key});

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(painter: _HolePainter());
}

class _HolePainter extends CustomPainter {
  const _HolePainter();

  static const _half = 20.0;
  static final _cracks = Path()
    ..moveTo(-12, -3)
    ..lineTo(-19, -9)
    ..moveTo(9, -9)
    ..lineTo(18, -17)
    ..moveTo(10, 6)
    ..lineTo(19, 10)
    ..moveTo(-6, 11)
    ..lineTo(-10, 19)
    ..moveTo(1, -13)
    ..lineTo(0, -20);
  static final _paper = _shape(const [
    Offset(0, -14), Offset(6, -11), Offset(12, -9), Offset(12, -2), //
    Offset(15, 4), Offset(9, 9), Offset(6, 14), Offset(-1, 12),
    Offset(-8, 13), Offset(-10, 6), Offset(-14, 1), Offset(-11, -5),
    Offset(-9, -11), Offset(-4, -11),
  ]);
  static final _dark = _shape(const [
    Offset(0, -10), Offset(4, -8), Offset(9, -7), Offset(9, -1), //
    Offset(11, 3), Offset(7, 6), Offset(4, 10), Offset(0, 9),
    Offset(-5, 10), Offset(-7, 5), Offset(-10, 1), Offset(-8, -4),
    Offset(-6, -8), Offset(-2, -8),
  ]);

  static Path _shape(List<Offset> points) => Path()..addPolygon(points, true);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.shortestSide / 2 / _half)
      ..drawPath(
        _cracks,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = const Color(0xFF07070D),
      )
      ..drawPath(_paper, Paint()..color = const Color(0xFFF4EDDA))
      ..drawPath(_dark, Paint()..color = const Color(0xFF05050A));
  }

  @override
  bool shouldRepaint(_HolePainter old) => false;
}

/// The dart that carries a vote: flat at its left, a point at its right, in one
/// colour with a paper line round it.
class VoteDart extends StatelessWidget {
  const VoteDart({
    super.key,
    required this.color,
    required this.point,
    required this.line,
  });

  final Color color;
  final double point;
  final double line;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _DartPainter(color, point, line));
}

class _DartPainter extends CustomPainter {
  const _DartPainter(this.color, this.point, this.line);

  final Color color;
  final double point;
  final double line;

  @override
  void paint(Canvas canvas, Size size) {
    final (w, h) = (size.width, size.height);
    final shape = Path()
      ..addPolygon([
        const Offset(0, 1),
        Offset(w - point, 0),
        Offset(w, h / 2),
        Offset(w - point, h),
        Offset(0, h - 1),
      ], true);
    canvas
      ..drawPath(shape, Paint()..color = color)
      ..drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = line
          ..strokeJoin = StrokeJoin.round
          ..color = BoardEndPaper.line,
      );
  }

  @override
  bool shouldRepaint(_DartPainter old) =>
      old.color != color || old.point != point || old.line != line;
}

/// The check on a paper that has been pressed, drawn as with a pen.
class Check extends StatelessWidget {
  const Check({super.key, required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _CheckPainter(color));
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    Path()
      ..moveTo(size.width * 0.1, size.height * 0.55)
      ..lineTo(size.width * 0.38, size.height * 0.85)
      ..lineTo(size.width * 0.92, size.height * 0.15),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * 0.18
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );

  @override
  bool shouldRepaint(_CheckPainter old) => old.color != color;
}

/// The settings' cog.
class Cog extends StatelessWidget {
  const Cog({super.key, required this.color});

  final Color color;

  static const size = 26.0;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size.square(size), painter: _CogPainter(color));
}

class _CogPainter extends CustomPainter {
  const _CogPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.shortestSide / 40);
    final fill = Paint()..color = color;
    final tooth = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-3.6, -18, 7.2, 9),
      const Radius.circular(1.5),
    );
    for (var i = 0; i < 8; i++) {
      canvas
        ..drawRRect(tooth, fill)
        ..rotate(math.pi / 4);
    }
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addOval(Rect.fromCircle(center: Offset.zero, radius: 13))
        ..addOval(Rect.fromCircle(center: Offset.zero, radius: 5)),
      fill,
    );
  }

  @override
  bool shouldRepaint(_CogPainter old) => old.color != color;
}
