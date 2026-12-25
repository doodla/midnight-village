import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../../design_system/board/end_pieces.dart';
import '../../domain/end_bold_numbers.dart';
import '../../domain/end_bold_rope.dart';

/// A hanged friend's rope, straight up from their card to the beam.
class BoldEndStrip extends StatelessWidget {
  const BoldEndStrip({super.key, required this.rope, required this.picture});

  final BoldRope rope;
  final ui.Image? picture;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _painter(rope, picture));
}

/// The same rope round the card.
class BoldEndRing extends StatelessWidget {
  const BoldEndRing({super.key, required this.rope, required this.picture});

  final BoldRope rope;
  final ui.Image? picture;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _painter(rope, picture, corner: BoldEnd.ropeCorner));
}

RopePainter _painter(BoldRope rope, ui.Image? picture, {double? corner}) =>
    RopePainter(
      picture,
      thick: rope.thick,
      row: BoldEnd.ropeRow,
      shadeRow: BoldEnd.ropeShadeRow,
      shade: BoldEnd.ropeShade,
      from: rope.from,
      corner: corner,
    );
