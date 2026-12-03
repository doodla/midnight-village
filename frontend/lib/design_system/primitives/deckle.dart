import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'paper_grain.dart';

/// The edge of a piece of paper that was torn, not cut: a rectangle whose four
/// sides step in and out by a hair (a deckle), seeded so the same piece is
/// the same on every build and phone. [depth] is how far an edge may step in;
/// [step] the length of one nibble. A [torn] edge is the wider, rougher one
/// of a banner or a sheet's top: longer bites with the odd deep notch.
///
/// Only the paint changes: the layout box, the hit target and the text inside
/// are the plain rectangle's (`dimensions` is zero).
///
/// It is painted in parts ([inParts]): the whole paper in its middle is a
/// plain rectangle (a disc's, the square inside it), and only the thin bands
/// round it are drawn along the torn edge, so the phone never rasterises a
/// torn shape as big as the piece (on the web it did so for the fill, the
/// [grain], the line and each shadow copy, on every frame). Wax and pieces
/// too thin for a middle are drawn whole. The parts share no pixel and leave
/// none out; the few that move against the whole shape are listed in
/// `deckle_parts_test.dart`.
class DeckleBorder extends ShapeBorder {
  const DeckleBorder({
    required this.seed,
    this.depth = 2.4,
    this.step = 6,
    this.torn = false,
    this.side = BorderSide.none,
    this.round = false,
    this.blob = false,
    this.grain = false,
  });

  final int seed;
  final double depth;
  final double step;
  final bool torn;
  final BorderSide side;

  /// A disc, not a rectangle: a circle whose rim steps in and out by a hair
  /// (a cut disc of paper). [blob] smooths it into a drop of wax.
  final bool round;
  final bool blob;

  /// The paper's grain ([PaperGrain]) over the fill, under the edge line: in
  /// the shape, not a decoration's image, so it is painted in parts too.
  final bool grain;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  /// How far past the torn edge and its line a pixel may still be partly
  /// covered: the anti-aliasing of one device pixel, at any device pixel
  /// ratio of one or more and a piece drawn down to 0.7 of its size there.
  static const smoothing = 1.0;

  /// How far in from the rect the paper may be partly covered.
  double get reach => depth + side.width / 2 + smoothing;

  /// Where a piece cut at [rect] is whole paper, drawn as a plain rectangle
  /// (a disc's is the square inside its whole paper); null for a piece too
  /// thin to have a middle worth drawing apart, or wax (its rim is curves,
  /// which a clip would bend), which is drawn whole.
  Rect? plainMiddle(Rect rect) {
    if (blob) return null;
    final middle = round
        ? Rect.fromCircle(
            center: rect.center,
            radius: (rect.shortestSide / 2 - reach) / math.sqrt2,
          )
        : rect.deflate(reach);
    if (middle.width < reach || middle.height < reach) return null;
    return middle;
  }

  /// Paints [draw] once for each part of a piece cut at [rect]: the plain
  /// middle ([plainMiddle], `plain` true: whole paper, a rectangle will do)
  /// and the four bands round it (`plain` false: draw along the edge). Each
  /// part is clipped hard: three full-width rows, the middle one cut by
  /// full-height columns, so every side two parts share is one whole line
  /// (one ending part way along another leaves a crack once turned) and the
  /// parts share no pixel and leave none out at any ratio or tilt. A piece
  /// with no middle is one part. The canvas is saved round each, so [draw]
  /// may clip.
  void inParts(Canvas canvas, Rect rect, void Function(bool plain) draw) {
    final middle = plainMiddle(rect);
    if (middle == null) {
      canvas.save();
      draw(false);
      canvas.restore();
      return;
    }
    final outer = rect.inflate(reach);
    final row = Rect.fromLTRB(
      outer.left,
      middle.top,
      outer.right,
      middle.bottom,
    );
    for (final (clips, plain) in [
      ([Rect.fromLTRB(outer.left, outer.top, outer.right, middle.top)], false),
      for (final (left, right) in [
        (outer.left, middle.left),
        (middle.left, middle.right),
        (middle.right, outer.right),
      ])
        (
          [row, Rect.fromLTRB(left, outer.top, right, outer.bottom)],
          left == middle.left,
        ),
      (
        [Rect.fromLTRB(outer.left, middle.bottom, outer.right, outer.bottom)],
        false,
      ),
    ]) {
      canvas.save();
      for (final clip in clips) {
        canvas.clipRect(clip, doAntiAlias: false);
      }
      draw(plain);
      canvas.restore();
    }
  }

  /// A paint whose blur spreads past its part is drawn whole (a soft shadow;
  /// a blur of nothing is no blur).
  static bool _soft(Paint paint) {
    final blur = paint.maskFilter;
    return blur != null &&
        !BlurStyle.values.any((style) => blur == MaskFilter.blur(style, 0));
  }

  /// A number from 0 to 1 from [seed], the edge [edge] and nibble [i]
  /// (deterministic, no randomness).
  double _h(int edge, int i) {
    var x = (seed * 73856093) ^ (edge * 19349663) ^ (i * 83492791);
    x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
    x = (x ^ (x >> 16)) & 0x7fffffff;
    return (x % 1000) / 1000;
  }

  double _bite(int edge, int i) {
    final h = _h(edge, i);
    if (!torn) return depth * h;
    // A tear: mostly shallow, with the odd deep bite.
    return depth * (h < 0.12 ? 1 : 0.15 + 0.6 * h);
  }

  Path _roundPath(Rect rect) {
    final centre = rect.center;
    final radius = math.min(rect.width, rect.height) / 2;
    final n = math.max(10, (2 * math.pi * radius / step).round());
    final points = [
      for (var i = 0; i < n; i++)
        centre +
            Offset.fromDirection(
              2 * math.pi * i / n,
              radius - (blob ? depth * (0.3 + 1.4 * _h(0, i)) : _bite(0, i)),
            ),
    ];
    final path = Path();
    if (!blob) return path..addPolygon(points, true);
    // Wax: the rim runs through the midpoints, the points pulling it.
    Offset mid(int i) => (points[i % n] + points[(i + 1) % n]) / 2;
    path.moveTo(mid(n - 1).dx, mid(n - 1).dy);
    for (var i = 0; i < n; i++) {
      path.quadraticBezierTo(points[i].dx, points[i].dy, mid(i).dx, mid(i).dy);
    }
    return path..close();
  }

  Path _path(Rect rect) {
    if (round) return _roundPath(rect);
    final path = Path();
    final w = rect.width;
    final h = rect.height;
    final nx = math.max(2, (w / step).round());
    final ny = math.max(2, (h / step).round());
    // Top edge, left to right.
    path.moveTo(rect.left + _bite(0, 0) * 0.5, rect.top + _bite(0, 0));
    for (var i = 1; i <= nx; i++) {
      path.lineTo(rect.left + w * i / nx, rect.top + _bite(0, i));
    }
    // Right edge, top to bottom.
    for (var i = 1; i <= ny; i++) {
      path.lineTo(rect.right - _bite(1, i), rect.top + h * i / ny);
    }
    // Bottom edge, right to left.
    for (var i = 1; i <= nx; i++) {
      path.lineTo(rect.right - w * i / nx, rect.bottom - _bite(2, i));
    }
    // Left edge, bottom to top.
    for (var i = 1; i < ny; i++) {
      path.lineTo(rect.left + _bite(3, i), rect.bottom - h * i / ny);
    }
    path.close();
    return path;
  }

  /// The paths already cut, by what makes one (the edge's make and the rect):
  /// a piece whose paper is painted again (a new painter, a clip asked for
  /// again) is not torn again. A [Path] is only ever read after it is built;
  /// a caller that moves one ([Path.shift]) gets a copy. Oldest out first.
  static final _cut = <(int, double, double, bool, bool, bool, Rect), Path>{};
  static const _cutMost = 512;

  /// Where the last resting edge of each size was cut: a rect only, nothing
  /// is made for it (its path is in [_cut]).
  static final _restAt =
      <(int, double, double, bool, bool, bool, Size), Rect>{};

  /// Made only while a piece moves ([whileMoving]: a shadow tightening under
  /// a finger moves its rect each frame): one edge per size and where it was
  /// cut, moved ([Path.shift]) to each frame's rect. It starts from the
  /// resting edge of that size, so the frame the finger lands tears nothing.
  static final _shapes =
      <(int, double, double, bool, bool, bool, Size), (Path, Offset)>{};
  static var _moving = false;

  /// Paints a frame of a piece on its way between two resting places (a
  /// press's blend): its edges are moved copies, not cut again, and its
  /// passing rects are not kept. At rest every edge is cut where it lies and
  /// nothing more, as it always was.
  static void whileMoving(VoidCallback paint) {
    final was = _moving;
    _moving = true;
    try {
      paint();
    } finally {
      _moving = was;
    }
  }

  /// How many paths were torn (not found in the cache) since the app began:
  /// `paint_cache_test.dart` reads it.
  @visibleForTesting
  static int tornCount = 0;

  /// How many moved edges are kept ([whileMoving]'s, one per size).
  @visibleForTesting
  static int get movedKept => _shapes.length;

  Path _cached(Rect rect) {
    final key = (seed, depth, step, torn, round, blob, rect);
    final found = _cut.remove(key);
    if (found != null) return _cut[key] = found;
    if (_moving) return _moved(rect);
    // At rest: cut where it lies and kept, as before a press could move it;
    // only where it lies is noted for one.
    tornCount++;
    final path = _path(rect);
    if (_cut.length >= _cutMost) _cut.remove(_cut.keys.first);
    final size = (seed, depth, step, torn, round, blob, rect.size);
    _restAt.remove(size);
    if (_restAt.length >= _cutMost) _restAt.remove(_restAt.keys.first);
    _restAt[size] = rect;
    return _cut[key] = path;
  }

  /// While moving: the edge of this size moved to [rect], from the resting
  /// one where there is one, else cut once at the origin. Its passing rects
  /// are not kept.
  Path _moved(Rect rect) {
    final size = (seed, depth, step, torn, round, blob, rect.size);
    var shape = _shapes.remove(size);
    if (shape == null) {
      final at = _restAt[size];
      final rest = at == null
          ? null
          : _cut[(seed, depth, step, torn, round, blob, at)];
      if (rest != null) {
        shape = (rest, at!.topLeft);
      } else {
        tornCount++;
        shape = (_path(Offset.zero & rect.size), Offset.zero);
      }
      if (_shapes.length >= _cutMost) _shapes.remove(_shapes.keys.first);
    }
    _shapes[size] = shape;
    return shape.$1.shift(rect.topLeft - shape.$2);
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _cached(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _cached(rect);

  /// The fill and each shadow copy: in parts, the middle a rectangle.
  @override
  bool get preferPaintInterior => true;

  @override
  void paintInterior(
    Canvas canvas,
    Rect rect,
    Paint paint, {
    TextDirection? textDirection,
  }) {
    final path = _cached(rect);
    if (_soft(paint)) {
      canvas.drawPath(path, paint);
      return;
    }
    inParts(
      canvas,
      rect,
      (plain) =>
          plain ? canvas.drawRect(rect, paint) : canvas.drawPath(path, paint),
    );
  }

  /// The grain, then the edge line (which never reaches the middle).
  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final line = side.style != BorderStyle.none && side.width > 0;
    if (!grain && !line) return;
    final path = _cached(rect);
    if (grain) {
      inParts(canvas, rect, (plain) {
        if (!plain) canvas.clipPath(path);
        PaperGrain.paintOver(canvas, rect);
      });
    }
    if (!line) return;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = side.width
      ..color = side.color;
    inParts(canvas, rect, (plain) {
      if (!plain) canvas.drawPath(path, stroke);
    });
  }

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) =>
      other is DeckleBorder &&
      other.seed == seed &&
      other.depth == depth &&
      other.step == step &&
      other.torn == torn &&
      other.round == round &&
      other.blob == blob &&
      other.grain == grain &&
      other.side == side;

  @override
  int get hashCode =>
      Object.hash(seed, depth, step, torn, side, round, blob, grain);
}

/// [child] cut out along a torn edge: what a `ClipPath` with a
/// `ShapeBorderClipper` of the [shape] is, painted in parts as the paper is
/// ([DeckleBorder.inParts]): the child is painted once in the plain middle,
/// unclipped by the edge, and once in each band, clipped by it. A child that
/// needs a layer of its own is clipped whole, as a `ClipPath` would.
class DeckleClip extends SingleChildRenderObjectWidget {
  const DeckleClip({super.key, required this.shape, super.child});

  final DeckleBorder shape;

  @override
  RenderClipPath createRenderObject(BuildContext context) =>
      _RenderDeckleClip(shape);

  @override
  void updateRenderObject(BuildContext context, RenderClipPath renderObject) =>
      (renderObject as _RenderDeckleClip).shape = shape;
}

class _RenderDeckleClip extends RenderClipPath {
  _RenderDeckleClip(this._shape)
    : super(
        clipper: ShapeBorderClipper(shape: _shape),
        clipBehavior: Clip.antiAlias,
      );

  DeckleBorder _shape;

  set shape(DeckleBorder value) {
    if (value == _shape) return;
    _shape = value;
    clipper = ShapeBorderClipper(shape: value);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null || needsCompositing) {
      super.paint(context, offset);
      return;
    }
    layer = null;
    final rect = offset & size;
    final path = _shape.getOuterPath(rect);
    _shape.inParts(context.canvas, rect, (plain) {
      if (!plain) context.canvas.clipPath(path);
      context.paintChild(child, offset);
    });
  }
}

/// A seed from any id (djb2 over its text; the same on every platform).
int deckleSeed(Object id) {
  var hash = 5381;
  for (final unit in id.toString().codeUnits) {
    hash = ((hash << 5) + hash + unit) & 0x7fffffff;
  }
  return hash;
}
