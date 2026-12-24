import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import 'standin_art.dart';
import 'standin_layout.dart';
import 'standin_paint.dart';

/// The rope from the coil to one sign and round it, worked out once: a row of
/// short pieces of the rope's picture, each turned and placed, ready to be
/// drawn from the coil on, as many as are out.
class RopeRun {
  /// To the sign at [to] on [side] (-1 left, 1 right); [given]: round it
  /// twice.
  factory RopeRun(
    StandinLayout layout,
    Offset to,
    double side, {
    required bool given,
  }) {
    final thick = layout.rope;
    final start = Offset(
      layout.middle,
      layout.hank.top + layout.hank.height * StandinArt.ropeLeaves,
    );
    final radius = layout.sign / 2 + thick * 0.45;
    final end =
        to +
        Offset(
          -side * radius * StandinArt.loopEndAcross,
          radius * StandinArt.loopEndDown,
        );
    final drop = layout.least ? 18.0 : 34.0;
    final one = Offset(
      start.dx + side * 4,
      start.dy + (end.dy - start.dy) * 0.6 + drop,
    );
    final two = Offset(
      end.dx - side * (layout.least ? 26 : 46),
      end.dy + (layout.least ? 14 : 26),
    );
    Offset curve(double t) {
      final u = 1 - t;
      return start * (u * u * u) +
          one * (3 * u * u * t) +
          two * (3 * u * t * t) +
          end * (t * t * t);
    }

    final from = math.atan2(0.6, -0.8 * side);
    const fine = 160;
    final path = [
      for (var i = 0; i <= fine; i++) curve(i / fine),
      for (var lap = 0; lap < (given ? 2 : 1); lap++)
        for (var i = 1; i <= fine; i++)
          to +
              Offset.fromDirection(
                from - side * i / fine * (math.pi * 2 + 0.2),
                radius + lap * thick * 0.85,
              ),
    ];
    return RopeRun._(path, thick);
  }

  factory RopeRun._(List<Offset> path, double thick) {
    final image = StandinArt.rope.pixels;
    final scale = thick / image.height;
    // Short enough to bend round a sign, and each a little over the next.
    final piece = thick * 0.7;
    final wide = (piece * 1.35) / scale;
    final places = <double>[];
    final cuts = <double>[];
    var gone = 0.0;
    var next = 0.0;
    for (var i = 1; i < path.length; i++) {
      final step = path[i] - path[i - 1];
      final length = step.distance;
      while (length > 0 && next <= gone + length) {
        final at = path[i - 1] + step * ((next - gone) / length);
        final cos = step.dx / length * scale;
        final sin = step.dy / length * scale;
        final half = image.height / 2;
        places.addAll([cos, sin, at.dx + sin * half, at.dy - cos * half]);
        final left = (next / scale) % (image.width - wide);
        cuts.addAll([left, 0, left + wide, image.height]);
        next += piece;
      }
      gone += length;
    }
    return RopeRun.of(Float32List.fromList(places), Float32List.fromList(cuts));
  }

  const RopeRun.of(this.places, this.cuts);

  final Float32List places;
  final Float32List cuts;

  int get pieces => places.length ~/ 4;
}

/// The rope, as many of its pieces as [out] says: one call a frame, and no
/// new shape or curve in any.
class RopePaint extends CustomPainter {
  RopePaint(this.pictures, this.run, this.out)
    : super(repaint: Listenable.merge([pictures.of(StandinArt.rope), out]));

  final StandinPictures pictures;
  final RopeRun run;

  /// The share of the rope that is out.
  final Animation<double> out;

  static final _paint = Paint()..filterQuality = FilterQuality.medium;

  @override
  void paint(Canvas canvas, Size size) {
    final ui.Image? image = pictures[StandinArt.rope];
    final shown = (run.pieces * out.value).ceil() * 4;
    if (image == null || shown == 0) return;
    canvas.drawRawAtlas(
      image,
      Float32List.sublistView(run.places, 0, shown),
      Float32List.sublistView(run.cuts, 0, shown),
      null,
      null,
      null,
      _paint,
    );
  }

  @override
  bool shouldRepaint(RopePaint old) => old.run != run || old.out != out;
}

/// The rope from the coil to the sign picked: it runs out there and loops
/// round it, and runs out again to another. The vote given, the second loop
/// goes on from where the first ended.
class StandinRope extends StatefulWidget {
  const StandinRope({
    super.key,
    required this.layout,
    required this.pictures,
    required this.to,
    required this.side,
    required this.given,
  });

  final StandinLayout layout;
  final StandinPictures pictures;
  final Offset to;
  final double side;
  final bool given;

  @override
  State<StandinRope> createState() => _StandinRopeState();
}

class _StandinRopeState extends State<StandinRope>
    with SingleTickerProviderStateMixin {
  late final _out = AnimationController(
    vsync: this,
    duration: Motion.signAfter,
  );
  late RopeRun _run = _lay();

  RopeRun _lay() =>
      RopeRun(widget.layout, widget.to, widget.side, given: widget.given);

  void _go(double from) =>
      Motion.within(context, Motion.signAfter) == Duration.zero
      ? _out.value = 1
      : _out.forward(from: from);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_out.value == 0) _go(0);
  }

  @override
  void didUpdateWidget(StandinRope old) {
    super.didUpdateWidget(old);
    final same = old.to == widget.to && old.layout == widget.layout;
    if (same && old.given == widget.given) return;
    final had = _run.pieces * _out.value;
    _run = _lay();
    _go(same ? math.min(1, had / _run.pieces) : 0);
  }

  @override
  void dispose() {
    _out.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: RopePaint(widget.pictures, _run, _out),
    ),
  );
}
