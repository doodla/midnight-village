import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../feel/motion_transform.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/skin.dart';

/// A seal cut from paper: a scalloped disc with a hard shadow under it, and
/// the stamp's impression pressed in it (a ring and a dot). It is what a
/// given vote is stamped with (09), on the dried-blood red row: red wax with
/// a bone impression.
///
/// It lands once when it first appears with [lands] true: it comes down from
/// [landFrom] times its size to rest over [Motion.quick] on [Motion.land] (a
/// short overshoot, under a tenth) and fades in over [Motion.press]; with
/// reduce motion, or [lands] false (a screen that opens already given), it
/// is just there. It grows from its lower right corner, so the growth goes up
/// and to the left, over the token it is stamped on and away from the name
/// beside it. Given a [landing], it comes down (and lifts off) by that.
class PaperSeal extends StatefulWidget {
  const PaperSeal({
    super.key,
    required this.size,
    this.lands = true,
    this.landing,
  });

  /// The disc's width and height.
  final double size;
  final bool lands;

  /// Whoever stamps it runs this from 0 (off the paper) to 1 (pressed on).
  final Animation<double>? landing;

  /// How large it is as it comes down, times its size.
  static const landFrom = 1.4;

  /// How far the room around a seal at rest reaches past its disc, as a share
  /// of its size: the tilt's corners (about a tenth each side).
  static const tiltReach = 0.1;

  /// The shadow's drop under the disc.
  static const drop = 2.0;

  /// The scalloped edge's lobes.
  static const lobes = 14;

  /// How far the edge dips between two lobes, as a share of the radius.
  static const scallop = 0.07;

  /// The seal's tilt at rest, in turns: stamped by hand, never square.
  static const tilt = -0.035;

  @override
  State<PaperSeal> createState() => _PaperSealState();
}

class _PaperSealState extends State<PaperSeal>
    with SingleTickerProviderStateMixin {
  // A ballot supplies its own animation, including a reversal on loss.
  AnimationController? _own;
  AnimationController get _controller => _own ??= AnimationController(
    vsync: this,
    duration: Motion.quick,
    value: widget.lands ? 0 : 1,
  );

  var _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started || !widget.lands || widget.landing != null) return;
    _started = true;
    if (Motion.within(context, Motion.quick) == Duration.zero) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  static final _fade = CurveTween(
    curve: Interval(
      0,
      Motion.press.inMilliseconds / Motion.quick.inMilliseconds,
    ),
  );

  static Matrix4 _turn(double t) =>
      Matrix4.rotationZ(PaperSeal.tilt * 2 * math.pi * (1.5 - 0.5 * t));

  static Matrix4 _shrink(double t) {
    final scale = 1 + (PaperSeal.landFrom - 1) * (1 - Motion.land.transform(t));
    return Matrix4.diagonal3Values(scale, scale, 1);
  }

  @override
  Widget build(BuildContext context) {
    final ground = context.ground;
    final paper = context.dress.isPaper;
    final landing = widget.landing ?? _controller;
    return ExcludeSemantics(
      child: FadeTransition(
        opacity: landing.drive(_fade),
        child: MotionTransform(
          animation: landing,
          matrix: _turn,
          alignment: Alignment.center,
          child: MotionTransform(
            animation: landing,
            matrix: _shrink,
            alignment: Alignment.bottomRight,
            // The scalloped edge and impression stay one picture as the
            // seal lands, even if the vote is confirmed on the way down.
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size.square(widget.size),
                painter: _SealPainter(
                  // Dressed up the seal is a disc of red wax pressed in bone;
                  // plain, a bone disc pressed in red.
                  paper: paper ? ground.danger : ground.paper,
                  shadow:
                      ground.elevation.card.layers.firstOrNull?.color ??
                      ground.shadow,
                  mark: paper ? ground.onDanger : ground.danger,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SealPainter extends CustomPainter {
  _SealPainter({required this.paper, required this.shadow, required this.mark});

  final Color paper;
  final Color shadow;
  final Color mark;

  Path _edge(Offset centre, double radius) {
    final path = Path();
    const steps = 120;
    for (var i = 0; i <= steps; i++) {
      final angle = 2 * math.pi * i / steps;
      final dip =
          PaperSeal.scallop * (0.5 + 0.5 * math.cos(PaperSeal.lobes * angle));
      final r = radius * (1 - dip);
      final point = centre + Offset(math.cos(angle), math.sin(angle)) * r;
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.width / 2;
    final edge = _edge(centre, radius);
    canvas
      ..drawPath(
        edge.shift(const Offset(0, PaperSeal.drop)),
        Paint()..color = shadow,
      )
      ..drawPath(edge, Paint()..color = paper);
    final impression = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: centre, radius: radius * 0.62))
      ..addOval(Rect.fromCircle(center: centre, radius: radius * 0.48))
      ..addOval(Rect.fromCircle(center: centre, radius: radius * 0.2));
    canvas.drawPath(impression, Paint()..color = mark);
  }

  @override
  bool shouldRepaint(_SealPainter old) =>
      paper != old.paper || shadow != old.shadow || mark != old.mark;
}
