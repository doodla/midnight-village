import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/elevation.dart';
import '../skin/skin.dart';

/// The one mark for "picked" and "done": a drop of ink-dark wax pressed on the
/// paper, its edge a little uneven and a tick cut from paper laid on it
/// (filled shapes with a shadow each: no stroke, no ring), in the ground's own mark colours (bone on night, ink on day and
/// paper; never amber, never a stock tick in a circle). A picked row or card
/// wears it on its corner ([PaperMarkCorner]); a button that is done wears it
/// before its word. It is a still picture: nothing animates, so reduced motion
/// shows it as it is.
///
/// Its sibling is [WaitingMark], the one sign for "still to go": the same drop
/// of wax with an hourglass on it.
class PaperMark extends StatelessWidget {
  const PaperMark({super.key, required this.size, this.color, this.onColor});

  /// Its width and height.
  final double size;

  /// The wax and the tick on it: the ground's `mark` and `onMark` when null.
  final Color? color;
  final Color? onColor;

  @override
  Widget build(BuildContext context) {
    final ground = context.ground;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(size),
          painter: _MarkPainter(
            glyph: _Glyph.tick,
            wax: color ?? ground.mark,
            ink: onColor ?? ground.onMark,
            cast: ground.shadow,
          ),
        ),
      ),
    );
  }
}

/// The one sign for "still to go" (04, 08, 09): a drop of navy wax with an
/// hourglass cut from bone paper on it. Its shape says it, not its colour; it
/// is never red. A player who is done wears none. On a name's tag it hangs
/// over the corner (`NameTag`), on a vote's slip it ends the row (`VoteSlip`),
/// on a button it hangs over the corner ([WaitingMarkCorner]). A still
/// picture, like [PaperMark]; it is read out by what wears it.
class WaitingMark extends StatelessWidget {
  const WaitingMark({super.key, required this.size});

  /// Its width and height.
  final double size;

  @override
  Widget build(BuildContext context) {
    final ground = context.ground;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(size),
          painter: _MarkPainter(
            glyph: _Glyph.hourglass,
            wax: context.skin.night.panel,
            ink: context.skin.night.text,
            cast: ground.shadow,
          ),
        ),
      ),
    );
  }
}

/// A [WaitingMark] on the upper corner of what is still to be done by this
/// phone's player and has no name on it (09's plaque), fading in and out.
class WaitingMarkCorner extends StatelessWidget {
  const WaitingMarkCorner({
    super.key,
    required this.child,
    required this.shown,
  });

  final Widget child;
  final bool shown;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      child,
      Positioned(
        top: -PaperMarkCorner.hang,
        right: -PaperMarkCorner.hang,
        child: IgnorePointer(
          child: AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: Motion.within(context, Motion.settle),
            curve: Motion.curve,
            child: WaitingMark(size: context.skin.parts.sealSize),
          ),
        ),
      ),
    ],
  );
}

/// A [PaperMark] on the upper corner of what is picked, half over its edge
/// (on a dressed screen; a plain one marks a pick by its ring alone).
class PaperMarkCorner extends StatelessWidget {
  const PaperMarkCorner({
    super.key,
    required this.child,
    required this.shown,
    this.seal = false,
  });

  /// What wears the mark.
  final Widget child;
  final bool shown;

  /// A seal (a picked chip's): the larger mark, hung further over the corner,
  /// in navy wax with a bone tick so it stands off bone paper.
  final bool seal;

  /// The mark's width, and how far it hangs over the corner.
  static const size = 22.0;
  static const hang = 8.0;

  @override
  Widget build(BuildContext context) {
    if (!context.dress.isPaper) return child;
    final parts = context.skin.parts;
    final ground = context.ground;
    final size = seal ? parts.sealSize : PaperMarkCorner.size;
    final hang = seal ? parts.sealHang : PaperMarkCorner.hang;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        if (shown)
          Positioned(
            top: -hang,
            right: -hang,
            child: IgnorePointer(
              child: PaperMark(
                size: size,
                color: seal ? ground.onMark : null,
                onColor: seal ? ground.mark : null,
              ),
            ),
          ),
      ],
    );
  }
}

/// What is laid on the wax.
enum _Glyph { tick, hourglass }

class _MarkPainter extends CustomPainter {
  const _MarkPainter({
    required this.glyph,
    required this.wax,
    required this.ink,
    required this.cast,
  });

  final _Glyph glyph;
  final Color wax;
  final Color ink;
  final Color cast;

  /// The wax's edge: this many bumps, each up to this much of the radius.
  static const _bumps = 7;
  static const _wobble = 0.07;

  Path _blob(Offset centre, double radius) {
    final path = Path();
    const steps = 36;
    for (var i = 0; i <= steps; i++) {
      final a = i / steps * math.pi * 2;
      final r = radius * (1 + _wobble * math.sin(a * _bumps + 0.6));
      final p = centre + Offset(math.cos(a), math.sin(a)) * r;
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width;
    final centre = size.center(Offset.zero);
    final radius = unit * 0.46;
    // What it casts: the paper shadow, as flat steps.
    for (final shadow in PaperShadow.of(Offset(0, unit * 0.12), cast)) {
      canvas.drawPath(
        _blob(centre + shadow.offset, radius + shadow.spreadRadius * 0.5),
        Paint()..color = shadow.color,
      );
    }
    canvas.drawPath(_blob(centre, radius), Paint()..color = wax);
    // The glyph: a paper cut with its own small shadow on the wax.
    final cut = switch (glyph) {
      _Glyph.tick => _tick(centre, unit),
      _Glyph.hourglass => _hourglass(centre, unit),
    };
    canvas
      ..drawPath(
        cut.shift(Offset(0, unit * 0.035)),
        Paint()..color = cast.withValues(alpha: 0.4),
      )
      ..drawPath(cut, Paint()..color = ink);
  }

  /// The hourglass as one filled shape: a cap and a foot, and between them two
  /// bulbs drawn in to a waist.
  Path _hourglass(Offset centre, double unit) {
    final cap = unit * 0.21;
    final bulb = unit * 0.16;
    final waist = unit * 0.028;
    final top = unit * 0.27;
    final bar = unit * 0.075;
    final glass = top - bar;
    final path = Path()
      ..addRect(Rect.fromLTRB(-cap, -top, cap, -glass))
      ..addRect(Rect.fromLTRB(-cap, glass, cap, top))
      ..moveTo(-bulb, -glass)
      ..lineTo(bulb, -glass)
      ..cubicTo(bulb, -glass * 0.4, waist, -glass * 0.3, waist, 0)
      ..cubicTo(waist, glass * 0.3, bulb, glass * 0.4, bulb, glass)
      ..lineTo(-bulb, glass)
      ..cubicTo(-bulb, glass * 0.4, -waist, glass * 0.3, -waist, 0)
      ..cubicTo(-waist, -glass * 0.3, -bulb, -glass * 0.4, -bulb, -glass)
      ..close();
    return path.shift(centre);
  }

  /// The tick as one filled shape: two tapering bars meeting at the turn, a
  /// short stroke down and a long one up, heavier at the turn.
  Path _tick(Offset centre, double unit) {
    final start = centre + Offset(-unit * 0.2, unit * 0.01);
    final turn = centre + Offset(-unit * 0.04, unit * 0.15);
    final end = centre + Offset(unit * 0.22, -unit * 0.17);
    final down = unit * 0.115 / 2;
    final up = unit * 0.085 / 2;
    // The bars' sides, from each bar's normal.
    Offset normal(Offset a, Offset b) {
      final d = b - a;
      return Offset(-d.dy, d.dx) / d.distance;
    }

    final n1 = normal(start, turn);
    final n2 = normal(turn, end);
    final nTurn = (n1 + n2) / (n1 + n2).distance;
    return Path()
      ..moveTo((start + n1 * down).dx, (start + n1 * down).dy)
      ..lineTo((turn + nTurn * up * 1.2).dx, (turn + nTurn * up * 1.2).dy)
      ..lineTo((end + n2 * up).dx, (end + n2 * up).dy)
      ..lineTo((end - n2 * up).dx, (end - n2 * up).dy)
      ..lineTo((turn - nTurn * up * 0.9).dx, (turn - nTurn * up * 0.9).dy)
      ..lineTo((start - n1 * down).dx, (start - n1 * down).dy)
      ..close();
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.glyph != glyph ||
      old.wax != wax ||
      old.ink != ink ||
      old.cast != cast;
}
