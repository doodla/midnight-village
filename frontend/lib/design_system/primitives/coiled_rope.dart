import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../skin/skin.dart';
import 'paper_light.dart';
import 'shared_sign.dart';

/// "No one": a rope coiled flat and never used, cut from paper. A spiral of
/// hemp a little warmer than bone, its twists cut in darker, its end frayed,
/// with one shadow away from the light. Filled shapes only, never a stroke.
/// It stands where a player's sigil would (the vote's last row, the end
/// board's No one piece), [size] across.
class CoiledRope extends StatelessWidget {
  const CoiledRope({super.key, required this.size});

  final double size;

  /// How far the hemp is warmed from bone toward the lantern's amber.
  static const warmth = 0.28;

  /// How dark a twist is cut, toward the shadow's ink.
  static const twistDepth = 0.45;

  /// The rope's thickness, as a share of [size].
  static const thickness = 0.12;

  /// How many turns the coil makes.
  static const turns = 2.6;

  @override
  Widget build(BuildContext context) {
    final ground = context.ground;
    final shadow =
        ground.elevation.card.layers.firstOrNull?.color ?? ground.shadow;
    final hemp = Color.lerp(ground.paper, ground.accent, warmth)!;
    return ExcludeSemantics(
      child: SharedSign(
        size: Size.square(size),
        painter: _RopePainter(
          hemp: hemp,
          twist: Color.lerp(hemp, shadow.withValues(alpha: 1), twistDepth)!,
          shadow: shadow,
          lean: PaperLight.of(context),
        ),
      ),
    );
  }
}

class _RopePainter extends SignPainter {
  const _RopePainter({
    required this.hemp,
    required this.twist,
    required this.shadow,
    required this.lean,
  });

  final Color hemp;
  final Color twist;
  final Color shadow;
  final double lean;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final width = s * CoiledRope.thickness;
    final centre = size.center(Offset.zero);
    final inner = width * 0.7;
    final pitch = width * 1.08;
    final sweep = CoiledRope.turns * 2 * math.pi;
    const start = -math.pi / 2;
    Offset at(double t) {
      final angle = start + t * sweep;
      final r = inner + pitch * t * CoiledRope.turns;
      return centre + Offset(math.cos(angle), math.sin(angle)) * r;
    }

    const steps = 220;
    final spine = [for (var i = 0; i <= steps; i++) at(i / steps)];
    final left = <Offset>[];
    final right = <Offset>[];
    for (var i = 0; i < spine.length; i++) {
      final a = spine[math.max(0, i - 1)];
      final b = spine[math.min(spine.length - 1, i + 1)];
      final d = b - a;
      final normal = Offset(-d.dy, d.dx) / d.distance;
      // The inner end is tucked under, so the rope narrows into the coil.
      final taper = math.min(1.0, i / (steps * 0.06) + 0.35);
      left.add(spine[i] + normal * (width / 2 * taper));
      right.add(spine[i] - normal * (width / 2 * taper));
    }
    final rope = Path()..addPolygon([...left, ...right.reversed], true);
    final frayed = _fray(spine, width);
    final drop = Offset(lean * s * 0.04, s * 0.05);
    canvas
      ..drawPath(rope.shift(drop), Paint()..color = shadow)
      ..drawPath(frayed.shift(drop), Paint()..color = shadow)
      ..drawPath(rope, Paint()..color = hemp)
      ..drawPath(frayed, Paint()..color = hemp);
    canvas
      ..save()
      ..clipPath(rope);
    final twists = Path();
    var travelled = 0.0;
    final every = width * 0.85;
    for (var i = 1; i < spine.length; i++) {
      final step = spine[i] - spine[i - 1];
      travelled += step.distance;
      if (travelled < every) continue;
      travelled = 0;
      final along = step / step.distance;
      final across = Offset(-along.dy, along.dx);
      // A twist runs across the rope on the slant, as a lay of hemp does.
      final lay = (across + along * 0.7) * width * 0.75;
      final thin = along * width * 0.13;
      final p = spine[i];
      twists.addPolygon([
        p - lay - thin,
        p + lay - thin,
        p + lay + thin,
        p - lay + thin,
      ], true);
    }
    canvas
      ..drawPath(twists, Paint()..color = twist)
      ..restore();
  }

  /// The free end: three short strands fanned out past the coil's last turn.
  Path _fray(List<Offset> spine, double width) {
    final end = spine.last;
    final before = spine[spine.length - 4];
    final along = (end - before) / (end - before).distance;
    final across = Offset(-along.dy, along.dx);
    final path = Path();
    for (final spread in const [-0.32, 0.0, 0.32]) {
      final base = end + across * (width * spread);
      final tip = base + (along + across * spread * 0.9) * width * 0.75;
      path.addPolygon([
        base - across * (width * 0.16),
        base + across * (width * 0.16),
        tip,
      ], true);
    }
    return path;
  }

  @override
  Object get look => (hemp, twist, shadow, lean);

  /// The frayed end and the shadow lie a little outside the square.
  @override
  Rect reach(Size size) =>
      (Offset.zero & size).inflate(size.shortestSide * 0.15);
}
