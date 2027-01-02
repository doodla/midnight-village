import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../skin/skin.dart';

/// The sign for a friend whose phone is silent (locked, or off): a small
/// phone lying face down, a little askew, its two lenses in the corner. It
/// stands where the hourglass (`WaitingMark`) would, at the end of a tag
/// (`NameTag`) or of a vote's row (`VoteSlip`): the table does not wait for
/// that phone, and its player keeps their sigil. A still picture, read out by what wears it.
class PhoneMark extends StatelessWidget {
  const PhoneMark({
    super.key,
    required this.height,
    required this.ink,
    required this.paper,
  });

  final double height;

  /// The phone, in the ink of the paper it lies on, and its camera, in the
  /// paper's own colour.
  final Color ink;
  final Color paper;

  static const _wide = 0.55;

  static double widthOf(double height) => height * _wide;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(widthOf(height), height),
      painter: _PhonePainter(ink, paper, context.ground.shadow),
    ),
  );
}

class _PhonePainter extends CustomPainter {
  const _PhonePainter(this.ink, this.paper, this.cast);

  final Color ink;
  final Color paper;
  final Color cast;

  /// How far it lies askew.
  static const _askew = 7 * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final centre = size.center(Offset.zero);
    final phone = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(w * 0.2),
    );
    final camera = RRect.fromLTRBR(
      w * 0.12,
      w * 0.12,
      w * 0.52,
      w * 0.84,
      Radius.circular(w * 0.16),
    );
    final on = Paint()..color = ink;
    canvas
      ..save()
      ..translate(centre.dx, centre.dy)
      ..rotate(_askew)
      ..translate(-centre.dx, -centre.dy)
      ..drawRRect(
        phone.shift(Offset(0, w * 0.1)),
        Paint()..color = cast.withValues(alpha: 0.35),
      )
      ..drawRRect(phone, on)
      ..drawRRect(camera, Paint()..color = paper)
      ..drawCircle(Offset(w * 0.32, w * 0.31), w * 0.11, on)
      ..drawCircle(Offset(w * 0.32, w * 0.65), w * 0.11, on)
      ..restore();
  }

  @override
  bool shouldRepaint(_PhonePainter old) =>
      old.ink != ink || old.paper != paper || old.cast != cast;
}
