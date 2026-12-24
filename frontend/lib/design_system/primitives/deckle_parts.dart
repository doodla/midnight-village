import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// A torn piece cut at one rect, in the parts it is painted in: its plain
/// [middle], whole paper, drawn as a rectangle, and four bands round it (top,
/// left, right, bottom), each drawn with its own short outline: the run of
/// the torn edge that reaches into it, closed out of its sight. So a phone
/// rasterises a few pixels' depth along the edge, never the whole piece.
///
/// What a flat shadow of the piece still shows is cut thinner ([DeckleFall]).
///
/// Every part is clipped hard to rectangles: three strips across (above, by
/// and below the middle) and three down (left of, by and right of it), the
/// middle and the sides where the two meet. Two parts side by side are cut
/// by the very same edge of the very same strip, so they share no pixel and
/// leave none out at any ratio or turn (a turned rectangle's edge cut from
/// other corners would round otherwise and leave a speck); a rectangle clip
/// costs the graphics card nothing.
class DeckleParts {
  const DeckleParts._(this.whole, this.middle, this.bands, [this._by]);

  /// A piece drawn whole: too thin for a middle, or wax.
  const DeckleParts.whole(Path whole) : this._(whole, null, const []);

  /// The parts of the torn edge [points] (in order, closed; [whole] is that
  /// polygon) round the plain [middle]. [margin] is how far past a band its
  /// edge and line still reach its pixels; [gap] how far past that a band's
  /// outline is closed.
  factory DeckleParts.round(
    Path whole,
    List<Offset> points,
    Rect middle,
    double margin,
    double gap,
  ) {
    final (top, bottom) = (middle.top + margin, middle.bottom - margin);
    final (above, below) = (middle.top - margin, middle.bottom + margin);
    final ends = [
      _runs(points, _y, (lo, hi) => lo < top),
      _runs(points, _y, (lo, hi) => lo < below && hi > above),
      _runs(points, _y, (lo, hi) => hi > bottom),
    ];
    var sides = ends[1] ?? const [];
    if (sides.length == 2 && _meanX(sides[0]) > _meanX(sides[1])) {
      sides = [sides[1], sides[0]];
    }
    List<List<Offset>>? end(List<List<Offset>>? runs) =>
        runs?.length == 1 ? runs : null;
    List<List<Offset>>? side(int own, double at) {
      if (sides.length != 2) return null;
      final far = sides[1 - own];
      final xs = far.map((p) => p.dx);
      final dx = at - (own == 0 ? xs.reduce(math.min) : xs.reduce(math.max));
      return [
        sides[own],
        [for (final p in far) Offset(p.dx + dx, p.dy)],
      ];
    }

    final outlines = [
      end(ends[0]),
      side(0, middle.left + margin + gap),
      side(1, middle.right - margin - gap),
      end(ends[2]),
    ];
    if (outlines.contains(null)) return DeckleParts.whole(whole);
    final f = whole.getBounds().inflate(margin + gap);
    final by = Rect.fromLTRB(f.left, middle.top, f.right, middle.bottom);
    final clips = [
      (Rect.fromLTRB(f.left, f.top, f.right, middle.top), null),
      (Rect.fromLTRB(f.left, f.top, middle.left, f.bottom), by),
      (Rect.fromLTRB(middle.right, f.top, f.right, f.bottom), by),
      (Rect.fromLTRB(f.left, middle.bottom, f.right, f.bottom), null),
    ];
    return DeckleParts._(whole, middle, [
      for (var i = 0; i < 4; i++)
        DeckleBand(
          clips[i].$1,
          _closed(outlines[i]!),
          Path()..addPolygon(outlines[i]!.first, false),
          clips[i].$2,
        ),
    ], Rect.fromLTRB(middle.left, f.top, middle.right, f.bottom));
  }

  /// The whole edge, for what is not drawn in parts (a soft shadow, a clip).
  final Path whole;

  /// Whole paper, a rectangle; null for a piece drawn whole.
  final Rect? middle;

  final List<DeckleBand> bands;

  /// The strip down through the middle, clipped to with the sides' strip
  /// across ([DeckleBand.within]).
  final Rect? _by;

  /// These parts moved by [offset] (a piece on its way between two places).
  DeckleParts shift(Offset offset) => DeckleParts._(
    whole.shift(offset),
    middle?.shift(offset),
    [for (final band in bands) band.shift(offset)],
    _by?.shift(offset),
  );

  /// Paints [draw] once for each part, clipped hard to it: the middle with
  /// no outline (`fill` null: a rectangle will do), each band with its own
  /// (`fill` closed, `line` open, the edge line's). A piece drawn whole is
  /// one part, its outline [whole] for both. The canvas is saved round each,
  /// so [draw] may clip.
  void paint(Canvas canvas, void Function(Path? fill, Path? line) draw) {
    void part(Rect? clip, Path? fill, Path? line) {
      canvas.save();
      if (clip != null) canvas.clipRect(clip, doAntiAlias: false);
      draw(fill, line);
      canvas.restore();
    }

    final middle = this.middle;
    if (middle == null) {
      part(null, whole, whole);
      return;
    }
    final [top, left, right, bottom] = bands;
    canvas.save();
    canvas.clipRect(left.within!, doAntiAlias: false);
    part(_by ?? middle, null, null);
    part(left.clip, left.fill, left.line);
    part(right.clip, right.fill, right.line);
    canvas.restore();
    part(top.clip, top.fill, top.line);
    part(bottom.clip, bottom.fill, bottom.line);
  }

  /// The runs of the closed polygon [points] whose sides [touch] (given the
  /// side's lowest and highest place [along] one way), each as its points in
  /// order; null when every side does.
  static List<List<Offset>>? _runs(
    List<Offset> points,
    double Function(Offset) along,
    bool Function(double lo, double hi) touch,
  ) {
    final n = points.length;
    bool on(int i) {
      final (a, b) = (along(points[i % n]), along(points[(i + 1) % n]));
      return touch(math.min(a, b), math.max(a, b));
    }

    var start = 0;
    while (start < n && on(start)) {
      start++;
    }
    if (start == n) return null;
    final runs = <List<Offset>>[];
    List<Offset>? run;
    for (var i = start + 1; i <= start + n; i++) {
      if (on(i)) {
        (run ??= [points[i % n]]).add(points[(i + 1) % n]);
      } else if (run != null) {
        runs.add(run);
        run = null;
      }
    }
    return runs;
  }

  static double _x(Offset p) => p.dx;
  static double _y(Offset p) => p.dy;

  static double _meanX(List<Offset> run) =>
      run.fold(0.0, (sum, p) => sum + p.dx) / run.length;

  static Path _closed(List<List<Offset>> runs) =>
      Path()..addPolygon([for (final run in runs) ...run], true);
}

/// The top edge of a torn piece, its points from left to right.
class DeckleTop {
  DeckleTop(List<Offset> points)
    : _xs = Float64List.fromList([for (final p in points) p.dx]),
      _ys = Float64List.fromList([for (final p in points) p.dy]);

  final Float64List _xs;
  final Float64List _ys;

  /// The steepest it runs, as a length along it for each step across.
  late final double _steepest = () {
    var most = 0.0;
    for (var i = 1; i < _xs.length; i++) {
      most = math.max(
        most,
        ((_ys[i] - _ys[i - 1]) / (_xs[i] - _xs[i - 1])).abs(),
      );
    }
    return math.sqrt(1 + most * most);
  }();

  /// Whether a copy of this edge moved by [offset] lies at least [clear]
  /// under it all the way from [from] to [to]. The room between two such
  /// edges is least at a corner of one of them.
  bool hides(Offset offset, double from, double to, double clear) {
    final Offset(:dx, :dy) = offset;
    final least = clear * _steepest;
    var (i, j) = (1, 1);
    var x = from;
    while (true) {
      while (i < _xs.length - 1 && _xs[i] <= x) {
        i++;
      }
      while (j < _xs.length - 1 && _xs[j] + dx <= x) {
        j++;
      }
      if (_at(j, x - dx) + dy - _at(i, x) < least) return false;
      if (x >= to) return true;
      var next = to;
      if (_xs[i] > x) next = math.min(next, _xs[i]);
      if (_xs[j] + dx > x) next = math.min(next, _xs[j] + dx);
      x = next;
    }
  }

  double _at(int i, double x) {
    final (x0, y0) = (_xs[i - 1], _ys[i - 1]);
    return y0 + (_ys[i] - y0) * (x - x0) / (_xs[i] - x0);
  }
}

/// What a flat copy of a torn piece still shows, fallen from under the opaque
/// piece itself: all but its top edge, which the paper hides between [reach]
/// from the side it leans to and the other side. Its plain middle is a
/// rectangle; its left and right edges run up to its top, the one on the
/// leaning side round the corner as far as [reach]; its bottom is the
/// piece's own band. The parts meet as [DeckleParts]' do.
class DeckleFall {
  const DeckleFall._(
    this._parts,
    this._across,
    this._short,
    this._rest,
    this._far,
    this.near,
    this.far,
  );

  /// The fall of the piece [parts] with the torn edge [points], leaning left
  /// or right; null for a piece with no plain middle, or too narrow to hide
  /// anything between its corners. [margin] and [gap] as in
  /// [DeckleParts.round].
  static DeckleFall? of(
    DeckleParts parts,
    List<Offset> points,
    double margin,
    double gap, {
    required bool leansLeft,
    required double reach,
  }) {
    final middle = parts.middle;
    if (middle == null || middle.width <= reach + 2 * (margin + gap)) {
      return null;
    }
    final fromLeft = middle.left + margin + (leansLeft ? reach + gap : 0);
    final fromRight = middle.right - margin - (leansLeft ? 0 : reach + gap);
    final left = DeckleParts._runs(
      points,
      DeckleParts._x,
      (lo, hi) => lo < fromLeft,
    );
    final right = DeckleParts._runs(
      points,
      DeckleParts._x,
      (lo, hi) => hi > fromRight,
    );
    if (left?.length != 1 || right?.length != 1) return null;
    final f = parts.whole.getBounds().inflate(margin + gap);
    // Two strips that share an edge must both run out past the band across
    // them at any turn: Skia rounds the edge of a clip that fits inside the
    // clip before it otherwise than one it has to cut off, and a pixel at
    // the corner is then painted twice or not at all.
    final long = f.inflate(f.width);
    final (l, r) = (DeckleParts._closed(left!), DeckleParts._closed(right!));
    return DeckleFall._(
      parts,
      Rect.fromLTRB(f.left, f.top, f.right, middle.bottom),
      leansLeft
          ? Rect.fromLTRB(long.left, long.top, middle.right, long.bottom)
          : Rect.fromLTRB(middle.left, long.top, long.right, long.bottom),
      leansLeft
          ? Rect.fromLTRB(middle.left, middle.top, long.right, long.bottom)
          : Rect.fromLTRB(long.left, middle.top, middle.right, long.bottom),
      leansLeft
          ? Rect.fromLTRB(middle.right, long.top, long.right, long.bottom)
          : Rect.fromLTRB(long.left, long.top, middle.left, long.bottom),
      leansLeft ? l : r,
      leansLeft ? r : l,
    );
  }

  final DeckleParts _parts;

  /// Everything above the bottom band; within it everything but the far
  /// edge; within that the plain middle (the rest is the near edge's); and
  /// the far edge.
  final Rect _across;
  final Rect _short;
  final Rect _rest;
  final Rect _far;

  /// The outline of the edge on the leaning side, and of the other.
  final Path near;
  final Path far;

  /// Paints [draw] once for each part, clipped hard to it; its `fill` is
  /// null for the plain middle, where a rectangle will do.
  void paint(Canvas canvas, void Function(Path? fill) draw) {
    void part(Rect clip, Path? fill, [ClipOp op = ClipOp.intersect]) {
      canvas.save();
      canvas.clipRect(clip, clipOp: op, doAntiAlias: false);
      draw(fill);
      canvas.restore();
    }

    canvas.save();
    canvas.clipRect(_across, doAntiAlias: false);
    canvas.save();
    canvas.clipRect(_short, doAntiAlias: false);
    part(_rest, null);
    part(_rest, near, ClipOp.difference);
    canvas.restore();
    part(_far, far);
    canvas.restore();
    final bottom = _parts.bands.last;
    part(bottom.clip, bottom.fill);
  }
}

/// One band of a torn piece ([DeckleParts]): the strip it is clipped to
/// ([clip], and [within] for a side: the strip across by the middle), the
/// paper's outline there ([fill], closed) and the edge line's ([line], open).
class DeckleBand {
  const DeckleBand(this.clip, this.fill, this.line, [this.within]);

  final Rect clip;
  final Path fill;
  final Path line;
  final Rect? within;

  DeckleBand shift(Offset offset) => DeckleBand(
    clip.shift(offset),
    fill.shift(offset),
    line.shift(offset),
    within?.shift(offset),
  );
}
