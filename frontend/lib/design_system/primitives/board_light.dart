import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../skin/dress.dart';
import '../skin/skin.dart';

/// A card the light leaves as bright as it is: [card] turned by [angle] about
/// its centre, with the round [seal] over its corner. [open] is how far (0 the
/// light lies on it as on the rest, 1 not at all); null: 1.
typedef LightGap = ({
  Rect card,
  double angle,
  Rect? seal,
  double Function()? open,
});

/// The lantern's light on the board: a warm pool on each of [pools] (the living
/// winners' cards, pulled a little toward the light, laid on with the screen
/// blend), and two darkenings, round the lantern and at the board's edges, so
/// one light falls off; none of it on [gaps]. Everything is in the board's
/// coordinates and scrolls with it; nothing is worked out again while it moves.
/// Painted again on those ticks of [clock] alone that open a gap further.
class BoardLight extends StatelessWidget {
  const BoardLight({
    super.key,
    required this.size,
    required this.light,
    required this.pools,
    this.gaps = const [],
    this.clock,
  });

  final Size size;
  final Offset light;
  final List<Rect> pools;
  final List<LightGap> gaps;
  final Listenable? clock;

  @override
  Widget build(BuildContext context) {
    if (!context.dress.isPaper) return const SizedBox.shrink();
    final parts = context.skin.parts;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: CustomPaint(
          size: size,
          painter: _LightPainter(
            light: light,
            pools: pools,
            gaps: gaps,
            corner: Radius.circular(context.skin.shape.radiusTiny),
            clock: clock,
            shade: parts.boardShade,
            warm: parts.poolColor.withValues(alpha: parts.poolAlpha),
            pull: parts.poolPull,
            lanternShade: parts.vignetteLantern,
            edgeShade: parts.vignetteEdge,
          ),
        ),
      ),
    );
  }
}

/// Tells of a tick of [clock] only when one of [gaps] stands further open.
class _Opening extends Listenable {
  _Opening(this.clock, this.gaps);

  final Listenable clock;
  final List<LightGap> gaps;
  final _heard = <VoidCallback, VoidCallback>{};

  List<double> _now() => [for (final gap in gaps) gap.open?.call() ?? 1];

  @override
  void addListener(VoidCallback listener) {
    var last = _now();
    void hear() {
      final now = _now();
      if (listEquals(now, last)) return;
      last = now;
      listener();
    }

    _heard[listener] = hear;
    clock.addListener(hear);
  }

  @override
  void removeListener(VoidCallback listener) {
    if (_heard.remove(listener) case final hear?) clock.removeListener(hear);
  }
}

/// No clip by a path: cutting the gaps out of the board as one shape makes
/// the web draw a mask of the whole screen on the processor and send it, each
/// frame. So the light is laid in upright rectangles, and only the box round a
/// gap gets a layer, out of which the card and the seal are taken.
class _LightPainter extends CustomPainter {
  _LightPainter({
    required this.light,
    required this.pools,
    required this.gaps,
    required this.corner,
    required this.clock,
    required this.shade,
    required this.warm,
    required this.pull,
    required this.lanternShade,
    required this.edgeShade,
  }) : super(repaint: clock == null ? null : _Opening(clock, gaps));

  final Offset light;
  final List<Rect> pools;
  final List<LightGap> gaps;
  final Radius corner;
  final Listenable? clock;
  final Color shade;
  final Color warm;
  final double pull;
  final double lanternShade;
  final double edgeShade;

  @override
  void paint(Canvas canvas, Size size) {
    final board = Offset.zero & size;
    // The board's own edge is soft, and the light is laid past it.
    canvas.clipRect(board);
    final all = board.inflate(1);
    final shades = _shades(board, all);
    final glows = _glows(all);
    final open = [
      for (final gap in gaps)
        if (gap.open?.call() ?? 1.0 case final far when far > 0) (gap, far),
    ];
    final boxes = _apart([
      for (final (gap, _) in open)
        if (_boxOf(gap) case final box when box.overlaps(all))
          box.intersect(all),
    ]);
    for (final piece in _around(all, boxes)) {
      _lay(canvas, piece, shades);
      _lay(canvas, piece, glows);
    }
    for (final box in boxes) {
      for (final (blend, washes) in [
        (BlendMode.srcOver, shades),
        (BlendMode.screen, glows),
      ]) {
        if (!washes.any((wash) => wash.$1.overlaps(box))) continue;
        canvas.saveLayer(box, Paint()..blendMode = blend);
        _lay(canvas, box, washes);
        for (final (gap, far) in open) {
          if (_boxOf(gap).overlaps(box)) _take(canvas, gap, far);
        }
        canvas.restore();
      }
    }
  }

  /// The two darkenings, each with where it lies.
  List<(Rect, Paint)> _shades(Rect board, Rect all) => [
    // Dark at the edges.
    _wash(
      all,
      RadialGradient(
        center: Alignment.center,
        radius: 0.95,
        colors: [
          shade.withValues(alpha: 0),
          shade.withValues(alpha: 0),
          shade.withValues(alpha: edgeShade),
        ],
        stops: const [0, 0.55, 1],
      ).createShader(board),
    ),
    // Dark far from the lantern, light near it.
    _wash(
      all,
      RadialGradient(
        colors: [
          shade.withValues(alpha: 0),
          shade.withValues(alpha: 0),
          shade.withValues(alpha: lanternShade * 0.5),
        ],
        stops: const [0, 0.22, 1],
      ).createShader(
        Rect.fromCircle(center: light, radius: board.size.longestSide * 0.9),
      ),
    ),
  ];

  /// Warm on the winners, laid on with the screen blend.
  List<(Rect, Paint)> _glows(Rect all) => [
    for (final pool in pools)
      if (Rect.fromCircle(
            center: Offset.lerp(pool.center, light, pull)!,
            radius: pool.longestSide * 0.95,
          )
          case final glow when glow.overlaps(all))
        _wash(
          glow,
          RadialGradient(
            colors: [
              warm,
              warm.withValues(alpha: warm.a * 0.4),
              warm.withValues(alpha: 0),
            ],
            stops: const [0, 0.5, 1],
          ).createShader(glow),
          BlendMode.screen,
        ),
  ];

  /// With hard edges: rectangles side by side meet with no seam.
  static (Rect, Paint) _wash(
    Rect on,
    Shader shader, [
    BlendMode blend = BlendMode.srcOver,
  ]) => (
    on,
    Paint()
      ..isAntiAlias = false
      ..blendMode = blend
      ..shader = shader,
  );

  static void _lay(Canvas canvas, Rect piece, List<(Rect, Paint)> washes) {
    for (final (on, paint) in washes) {
      if (on.overlaps(piece)) canvas.drawRect(on.intersect(piece), paint);
    }
  }

  /// Takes [gap] out of the layer, [far] of the way. Part of the way, the card
  /// and its seal are one shape first: where they overlap nothing goes twice.
  void _take(Canvas canvas, LightGap gap, double far) {
    final whole = far >= 1;
    final paint = Paint();
    if (whole) {
      paint.blendMode = BlendMode.dstOut;
    } else {
      canvas.saveLayer(
        _boxOf(gap),
        Paint()
          ..blendMode = BlendMode.dstOut
          ..color = Color.from(alpha: far, red: 0, green: 0, blue: 0),
      );
    }
    final centre = gap.card.center;
    canvas
      ..save()
      ..translate(centre.dx, centre.dy)
      ..rotate(gap.angle)
      ..drawRRect(
        RRect.fromRectAndRadius(gap.card.shift(-centre), corner),
        paint,
      )
      ..restore();
    if (gap.seal case final seal?) canvas.drawOval(seal, paint);
    if (!whole) canvas.restore();
  }

  /// The upright box round [gap], its soft edge in it.
  static Rect _boxOf(LightGap gap) {
    final card = MatrixUtils.transformRect(
      Matrix4.rotationZ(gap.angle),
      gap.card.shift(-gap.card.center),
    ).shift(gap.card.center);
    return card.expandToInclude(gap.seal ?? card).inflate(1);
  }

  /// [boxes] with those that overlap made one.
  static List<Rect> _apart(List<Rect> boxes) {
    final apart = <Rect>[];
    for (var box in boxes) {
      while (true) {
        final met = apart.indexWhere(box.overlaps);
        if (met < 0) break;
        box = box.expandToInclude(apart.removeAt(met));
      }
      apart.add(box);
    }
    return apart;
  }

  /// [board] without [boxes], in rectangles that do not overlap.
  static List<Rect> _around(Rect board, List<Rect> boxes) {
    var pieces = [board];
    for (final box in boxes) {
      pieces = [
        for (final p in pieces)
          if (p.overlaps(box))
            ...[
              Rect.fromLTRB(p.left, p.top, p.right, box.top),
              Rect.fromLTRB(p.left, box.bottom, p.right, p.bottom),
              Rect.fromLTRB(
                p.left,
                math.max(p.top, box.top),
                box.left,
                math.min(p.bottom, box.bottom),
              ),
              Rect.fromLTRB(
                box.right,
                math.max(p.top, box.top),
                p.right,
                math.min(p.bottom, box.bottom),
              ),
            ].where((r) => !r.isEmpty)
          else
            p,
      ];
    }
    return pieces;
  }

  @override
  bool shouldRepaint(_LightPainter old) =>
      light != old.light ||
      warm != old.warm ||
      shade != old.shade ||
      pull != old.pull ||
      lanternShade != old.lanternShade ||
      edgeShade != old.edgeShade ||
      corner != old.corner ||
      clock != old.clock ||
      !listEquals(pools, old.pools) ||
      !listEquals(gaps, old.gaps);
}
