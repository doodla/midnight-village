import 'package:flutter/widgets.dart';

/// Two arrows side by side, one up and one down: the two changed places. Cut
/// shapes, filled, like every mark in this look.
class SwapArrows extends CustomPainter {
  const SwapArrows(this.ink);

  final Color ink;

  /// Its size before a line of words.
  static const besideWords = Size(22, 20);

  static const _shaft = 2.0;
  static const _headLong = 6.0;
  static const _headWide = 7.0;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = ink;
    void arrow(Offset from, Offset to) {
      final along = (to - from) / (to - from).distance;
      final side = Offset(-along.dy, along.dx);
      final neck = to - along * _headLong;
      final shaft = side * (_shaft / 2), wide = side * (_headWide / 2);
      canvas.drawPath(
        Path()..addPolygon([
          from + shaft,
          neck + shaft,
          neck + wide,
          to,
          neck - wide,
          neck - shaft,
          from - shaft,
        ], true),
        fill,
      );
    }

    final left = size.width / 4, right = size.width * 3 / 4;
    arrow(Offset(left, size.height), Offset(left, 0));
    arrow(Offset(right, 0), Offset(right, size.height));
  }

  @override
  bool shouldRepaint(SwapArrows old) => old.ink != ink;
}
