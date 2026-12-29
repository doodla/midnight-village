import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'deckle_parts.dart';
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
/// On native platforms [DeckleParts] paints a rectangle in the middle and
/// draws the torn edge in four thin bands. Browser renderers can round the
/// two sides of a hard clip differently, leaving a line of background right
/// through a sheet. Draw a single path on the web, including the clips and
/// shadows, whether or not a retained image fits the paper budget.
class DeckleBorder extends ShapeBorder {
  @visibleForTesting
  static bool whole = kIsWeb;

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

  DeckleParts _split(_Cut cut, [List<Offset>? points]) {
    if (cut.parts.length >= _readings) cut.parts.clear();
    if (whole) return DeckleParts.whole(cut.path);
    final middle = plainMiddle(cut.rect);
    if (middle == null) return DeckleParts.whole(cut.path);
    return DeckleParts.round(
      cut.path,
      points ?? _points(cut.rect),
      middle,
      reach - depth,
      smoothing,
    );
  }

  DeckleParts _parts(Rect rect) {
    final (cut, by) = _find(rect, split: true);
    final parts = cut.parts[reach] ??= _split(cut);
    return by == Offset.zero ? parts : parts.shift(by);
  }

  /// Every path the parts of this edge cut at [rect] draw: the whole edge,
  /// and each band's outline and line (`deckle_parts_test.dart`).
  @visibleForTesting
  List<Path> partPaths(Rect rect) {
    final parts = _parts(rect);
    return [
      parts.whole,
      for (final band in parts.bands) ...[band.fill, band.line],
    ];
  }

  /// How many sets of parts one cut edge keeps (one per line width it is
  /// drawn with: an edge is cut by its make and rect, its parts' bands by
  /// how far its line reaches too).
  static const _readings = 4;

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

  /// The points of the edge cut at [rect], in order round it: a disc's rim
  /// (wax's pulls) or the four torn sides of a rectangle.
  List<Offset> _points(Rect rect) {
    assert(++pointSets > 0);
    if (round) {
      final centre = rect.center;
      final radius = math.min(rect.width, rect.height) / 2;
      final n = math.max(10, (2 * math.pi * radius / step).round());
      return [
        for (var i = 0; i < n; i++)
          centre +
              Offset.fromDirection(
                2 * math.pi * i / n,
                radius - (blob ? depth * (0.3 + 1.4 * _h(0, i)) : _bite(0, i)),
              ),
      ];
    }
    final w = rect.width;
    final h = rect.height;
    final nx = math.max(2, (w / step).round());
    final ny = math.max(2, (h / step).round());
    return [
      Offset(rect.left + _bite(0, 0) * 0.5, rect.top + _bite(0, 0)),
      for (var i = 1; i <= nx; i++)
        Offset(rect.left + w * i / nx, rect.top + _bite(0, i)),
      for (var i = 1; i <= ny; i++)
        Offset(rect.right - _bite(1, i), rect.top + h * i / ny),
      for (var i = 1; i <= nx; i++)
        Offset(rect.right - w * i / nx, rect.bottom - _bite(2, i)),
      for (var i = 1; i < ny; i++)
        Offset(rect.left + _bite(3, i), rect.bottom - h * i / ny),
    ];
  }

  /// A fill needs both the edge and the bands. Share the vertices while
  /// building them without keeping a second copy beside the finished paths.
  _Cut _make(Rect rect, bool split) {
    tornCount++;
    final points = _points(rect);
    final cut = _Cut(rect, _path(points));
    if (split) cut.parts[reach] = _split(cut, points);
    return cut;
  }

  Path _path(List<Offset> points) {
    final path = Path();
    if (!blob) return path..addPolygon(points, true);
    // Wax: the rim runs through the midpoints, the points pulling it.
    final n = points.length;
    Offset mid(int i) => (points[i % n] + points[(i + 1) % n]) / 2;
    path.moveTo(mid(n - 1).dx, mid(n - 1).dy);
    for (var i = 0; i < n; i++) {
      path.quadraticBezierTo(points[i].dx, points[i].dy, mid(i).dx, mid(i).dy);
    }
    return path..close();
  }

  /// The edges already cut, by what makes one (the edge's make and the
  /// rect), each with its parts: a piece whose paper is painted again (a new
  /// painter, a clip asked for again) is not torn again. A [Path] is only
  /// ever read after it is built; a caller that moves one ([Path.shift]) gets
  /// a copy. Oldest out first.
  ///
  /// What one keeps is its points about three times over (the edge, the
  /// bands' outlines and their lines), 8 bytes a point: a phone-sized sheet
  /// at the finest step about 20 KB, a card about 8 KB; at most [_cutMost].
  static final _cut = <(int, double, double, bool, bool, bool, Rect), _Cut>{};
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
      <(int, double, double, bool, bool, bool, Size), (_Cut, Offset)>{};
  static var _moving = false;

  /// Drop cached paths and their positions under memory pressure.
  static void forget() {
    _cut.clear();
    _restAt.clear();
    _shapes.clear();
  }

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

  /// How often the vertices were calculated, including a split into bands.
  @visibleForTesting
  static int pointSets = 0;

  /// How many moved edges are kept ([whileMoving]'s, one per size).
  @visibleForTesting
  static int get movedKept => _shapes.length;

  /// The edge cut at [rect], and how far it must be moved to lie there: at
  /// rest it lies there already.
  (_Cut, Offset) _find(Rect rect, {bool split = false}) {
    final key = (seed, depth, step, torn, round, blob, rect);
    final found = _cut.remove(key);
    if (found != null) return (_cut[key] = found, Offset.zero);
    if (_moving) return _moved(rect, split);
    // At rest: cut where it lies and kept, as before a press could move it;
    // only where it lies is noted for one.
    final cut = _make(rect, split);
    if (_cut.length >= _cutMost) _cut.remove(_cut.keys.first);
    final size = (seed, depth, step, torn, round, blob, rect.size);
    _restAt.remove(size);
    if (_restAt.length >= _cutMost) _restAt.remove(_restAt.keys.first);
    _restAt[size] = rect;
    return (_cut[key] = cut, Offset.zero);
  }

  /// While moving: the edge of this size, from the resting one where there
  /// is one, else cut once at the origin. Its passing rects are not kept.
  (_Cut, Offset) _moved(Rect rect, bool split) {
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
        final origin = Offset.zero & rect.size;
        shape = (_make(origin, split), Offset.zero);
      }
      if (_shapes.length >= _cutMost) _shapes.remove(_shapes.keys.first);
    }
    _shapes[size] = shape;
    return (shape.$1, rect.topLeft - shape.$2);
  }

  Path _cached(Rect rect) {
    final (cut, by) = _find(rect);
    return by == Offset.zero ? cut.path : cut.path.shift(by);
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
    if (_soft(paint)) {
      canvas.drawPath(_cached(rect), paint);
      return;
    }
    final (cut, by) = _find(rect, split: true);
    final parts = cut.parts[reach] ??= _split(cut);
    if (by == Offset.zero) return _fill(canvas, rect, paint, parts);
    // A shader is anchored to the caller's coordinates. For a moving shadow
    // or solid fill move the canvas instead of copying nine paths per copy.
    if (paint.shader != null) {
      return _fill(canvas, rect, paint, parts.shift(by));
    }
    canvas
      ..save()
      ..translate(by.dx, by.dy);
    _fill(canvas, cut.rect, paint, parts);
    canvas.restore();
  }

  void _fill(Canvas canvas, Rect rect, Paint paint, DeckleParts parts) {
    parts.paint(
      canvas,
      (fill, _) => fill == null
          ? canvas.drawRect(rect, paint)
          : canvas.drawPath(fill, paint),
    );
  }

  /// The grain, then the edge line (which never reaches the middle).
  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final line = side.style != BorderStyle.none && side.width > 0;
    if (!grain && !line) return;
    final parts = _parts(rect);
    if (grain) PaperGrain.paintParts(canvas, rect, parts);
    if (!line) return;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = side.width
      ..color = side.color;
    parts.paint(canvas, (_, outline) {
      if (outline != null) canvas.drawPath(outline, stroke);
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
/// ([DeckleParts]): the child is painted once in the plain middle,
/// unclipped by the edge, and once in each band, clipped by it. A child that
/// needs a layer of its own is clipped whole, as a `ClipPath` would, on
/// every frame: what animates well inside the edge (a hold ring) goes over
/// it instead, in a `ClipRect` of the plain middle ([DeckleMiddle]).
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
    _shape._parts(offset & size).paint(context.canvas, (fill, _) {
      if (fill != null) context.canvas.clipPath(fill);
      context.paintChild(child, offset);
    });
  }
}

/// The plain middle of a piece torn by [shape] ([DeckleBorder.plainMiddle]),
/// as a rectangle clip: what lies there needs no torn clip, so a layer of
/// its own costs a scissor, not a torn mask on every frame. A piece too thin
/// for a middle gives the rect inside its deepest bite.
class DeckleMiddle extends CustomClipper<Rect> {
  const DeckleMiddle(this.shape);

  final DeckleBorder shape;

  @override
  Rect getClip(Size size) {
    final rect = Offset.zero & size;
    return shape.plainMiddle(rect) ?? rect.deflate(shape.reach);
  }

  @override
  bool shouldReclip(DeckleMiddle oldClipper) => oldClipper.shape != shape;
}

/// An edge cut at [rect] ([path]) and its parts, by how far its line
/// reaches ([DeckleBorder._readings] of them).
class _Cut {
  _Cut(this.rect, this.path);

  final Rect rect;
  final Path path;
  final parts = <double, DeckleParts>{};
}

/// A seed from any id (djb2 over its text; the same on every platform).
int deckleSeed(Object id) {
  var hash = 5381;
  for (final unit in id.toString().codeUnits) {
    hash = ((hash << 5) + hash + unit) & 0x7fffffff;
  }
  return hash;
}
