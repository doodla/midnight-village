import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../primitives/paper_grain.dart';
import '../primitives/paper_light.dart';
import '../skin/elevation.dart';
import '../skin/skin.dart';

/// A small sheep cut from paper, for whoever lies awake: wool in the
/// ground's paper, head and legs in light slate, a dark ear, no outline and
/// no face.
///
/// It knows nothing of where it stands: it is handed the two [ends] of its
/// ground, in the box it is given, and its [height], and stands on the first,
/// looking at the second. Any edge will do, a level one or not.
class CountingSheep extends StatelessWidget {
  const CountingSheep({super.key, required this.ends, required this.height});

  /// Where its feet stand, and where they would after a jump.
  final (Offset, Offset) ends;

  /// Feet to tuft.
  final double height;

  /// How wide it is for a [height].
  static double widthFor(double height) => height * _Cut.width / _Cut.height;

  @override
  Widget build(BuildContext context) {
    final ground = context.ground;
    final (here, there) = ends;
    return CustomPaint(
      painter: _SheepPainter(
        feet: here,
        looksRight: there.dx >= here.dx,
        height: height,
        wool: ground.paper,
        edge: ground.paperEdge,
        bare: context.skin.parts.donePaper,
        ear: context.skin.parts.gonePaper,
        shadow: ground.shadow,
        lean: PaperLight.of(context),
      ),
    );
  }
}

/// The sheep's pieces, looking right, its feet's middle at the origin.
abstract final class _Cut {
  static const width = 42.0;
  static const height = 32.4;

  static const _lobes = 11;
  static const _body = Rect.fromLTRB(-18, -30.5, 12, -10.5);

  static final Path wool = _wool();
  static final Path tuft = _piece(const [
    Offset(8.6, -26.4),
    Offset(8.8, -30),
    Offset(12, -32.4),
    Offset(16, -31.6),
    Offset(18.4, -28.4),
    Offset(17, -25.4),
    Offset(12.6, -24.6),
  ]);
  static final Path head = _piece(const [
    Offset(8.6, -25.6),
    Offset(13, -27.6),
    Offset(18, -26),
    Offset(21.6, -20),
    Offset(22.4, -15.4),
    Offset(20, -13),
    Offset(15.6, -13.6),
    Offset(10.6, -18.4),
  ]);
  static final Path ear = _piece(const [
    Offset(11.6, -25),
    Offset(6, -24.4),
    Offset(3.4, -20.6),
    Offset(5.4, -18.6),
    Offset(9.6, -20),
  ]);
  static final Path legs = [-11.5, -7.5, 3.0, 7.0].fold(
    Path(),
    (legs, x) => legs
      ..addPath(
        _piece([
          Offset(x - 1.6, -10),
          Offset(x + 1.6, -10),
          Offset(x + 1.3, 0),
          Offset(x - 1.4, 0),
        ]),
        Offset.zero,
      ),
  );

  static Path _piece(List<Offset> corners) => Path()..addPolygon(corners, true);

  /// Scallops cut round an oval, no two quite alike.
  static Path _wool() {
    Offset at(int i) {
      final turn = (i + 0.18 * math.sin(i * 2.4)) / _lobes * 2 * math.pi;
      return _body.center +
          Offset(
            math.cos(turn) * _body.width / 2,
            math.sin(turn) * _body.height / 2,
          );
    }

    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i <= _lobes; i++) {
      final from = at(i - 1);
      final to = at(i % _lobes);
      path.arcToPoint(to, radius: Radius.circular((to - from).distance * 0.62));
    }
    return path..close();
  }
}

class _SheepPainter extends CustomPainter {
  const _SheepPainter({
    required this.feet,
    required this.looksRight,
    required this.height,
    required this.wool,
    required this.edge,
    required this.bare,
    required this.ear,
    required this.shadow,
    required this.lean,
  });

  final Offset feet;
  final bool looksRight;
  final double height;
  final Color wool;
  final Color edge;
  final Color bare;
  final Color ear;
  final Color shadow;
  final double lean;

  /// How thick its paper is and how far its shadow falls, in the cut's own
  /// measure.
  static const _thick = Offset(0, 1.1);
  static const _drop = 2.2;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = height / _Cut.height;
    canvas
      ..save()
      ..translate(feet.dx, feet.dy)
      ..scale(looksRight ? scale : -scale, scale);
    // The light stays where it is when the sheep turns round.
    final side = looksRight ? lean : -lean;
    for (final cast in PaperShadow.of(Offset(side * _drop, _drop), shadow)) {
      final paint = Paint()..color = cast.color;
      for (final piece in [_Cut.wool, _Cut.head, _Cut.legs]) {
        canvas.drawPath(piece.shift(cast.offset), paint);
      }
    }
    canvas.drawPath(_Cut.legs, Paint()..color = bare);
    _lay(canvas, _Cut.wool);
    canvas
      ..drawPath(_Cut.head.shift(_thick), Paint()..color = shadow)
      ..drawPath(_Cut.head, Paint()..color = bare)
      ..drawPath(_Cut.ear.shift(_thick), Paint()..color = shadow)
      ..drawPath(_Cut.ear, Paint()..color = ear);
    _lay(canvas, _Cut.tuft);
    canvas.restore();
  }

  /// A piece of wool: its paper's edge, then its face with the grain.
  void _lay(Canvas canvas, Path piece) {
    canvas
      ..drawPath(piece.shift(_thick), Paint()..color = edge)
      ..drawPath(piece, Paint()..color = wool);
    PaperGrain.paintIn(canvas, piece.getBounds(), piece);
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_SheepPainter old) =>
      old.feet != feet ||
      old.looksRight != looksRight ||
      old.height != height ||
      old.wool != wool ||
      old.edge != edge ||
      old.bare != bare ||
      old.ear != ear ||
      old.shadow != shadow ||
      old.lean != lean;
}
