import 'package:flutter/widgets.dart';

/// The sign for a friend whose phone is silent (locked, or off): a small
/// phone lying face down, its one lens in the corner. It stands where the
/// hourglass (`WaitingMark`) would, at the end of a tag (`NameTag`) or of a
/// vote's row (`VoteSlip`): the table does not wait for that phone, and its
/// player keeps their sigil. A still picture, read out by what wears it.
class PhoneMark extends StatelessWidget {
  const PhoneMark({
    super.key,
    required this.height,
    required this.ink,
    required this.paper,
  });

  final double height;

  /// The phone, in the ink of the paper it lies on, and its lens, in the
  /// paper's own colour.
  final Color ink;
  final Color paper;

  static const _wide = 0.55;

  static double widthOf(double height) => height * _wide;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(widthOf(height), height),
      painter: _PhonePainter(ink, paper),
    ),
  );
}

class _PhonePainter extends CustomPainter {
  const _PhonePainter(this.ink, this.paper);

  final Color ink;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(w * 0.2)),
        Paint()..color = ink,
      )
      ..drawCircle(
        Offset(w * 0.31, w * 0.31),
        w * 0.17,
        Paint()..color = paper,
      );
  }

  @override
  bool shouldRepaint(_PhonePainter old) => old.ink != ink || old.paper != paper;
}
