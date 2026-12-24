import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../design_system/layout/space.dart';
import '../../../design_system/skin/skin.dart';

/// The ground a row of houses stands on: a paper hill, torn along its top,
/// solid under the names and gone into the village below them.
class StreetGround extends StatelessWidget {
  const StreetGround({super.key, required this.seed});

  /// Which hill: no two rows are torn alike.
  final int seed;

  /// How far the hill goes on under what comes next, so a row without names
  /// stands on as much of it as any.
  static const below = Space.xl;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _GroundPaint(context.skin.night.panel, seed: seed));
}

class _GroundPaint extends CustomPainter {
  const _GroundPaint(this.color, {required this.seed});

  final Color color;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final torn = math.Random(seed);
    final edge = Path()..moveTo(0, size.height);
    for (var x = 0.0; x < size.width; x += 9 + torn.nextDouble() * 9) {
      edge.lineTo(x, torn.nextDouble() * Space.xxs);
    }
    edge
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..close();
    final solid = 1 - StreetGround.below * 1.5 / size.height;
    canvas.drawPath(
      edge,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [solid.clamp(0, 1), 1],
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_GroundPaint old) =>
      color != old.color || seed != old.seed;
}
