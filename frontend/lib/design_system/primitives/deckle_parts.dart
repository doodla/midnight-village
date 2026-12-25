import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// A torn piece cut at one rect, in the parts it is painted in: its plain
/// [middle], whole paper, drawn as a rectangle, and four bands round it (top,
/// left, right, bottom), each drawn with its own short outline: the run of
/// the torn edge that reaches into it, closed out of its sight. So a phone
/// rasterises a few pixels' depth along the edge, never the whole piece.
///
/// Every part is clipped hard to rectangles: three strips across (above, by
/// and below the middle) and three down (left of, by and right of it), the
/// middle and the sides where the two meet. Two parts side by side are cut
/// by the very same edge of the very same strip, so they share no pixel and
/// leave none out at any ratio or turn (a turned rectangle's edge cut from
/// other corners would round otherwise and leave a speck); a rectangle clip
/// costs the graphics card nothing.
class DeckleParts {
  DeckleParts._(this._whole, this.middle, this.bands, [this._by]);

  /// A piece drawn whole: too thin for a middle, or wax.
  DeckleParts.whole(Path Function() whole) : this._(whole, null, const []);

  /// The parts of the torn edge [points] (in order, closed; [whole] makes
  /// that polygon) round the plain [middle]. [margin] is how far past a band
  /// its edge and line still reach its pixels; [gap] how far past that a
  /// band's outline is closed.
  factory DeckleParts.round(
    Path Function() whole,
    List<Offset> points,
    Rect middle,
    double margin,
    double gap,
  ) {
    final (top, bottom) = (middle.top + margin, middle.bottom - margin);
    final (above, below) = (middle.top - margin, middle.bottom + margin);
    final ends = [
      _runs(points, (lo, hi) => lo < top),
      _runs(points, (lo, hi) => lo < below && hi > above),
      _runs(points, (lo, hi) => hi > bottom),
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
    final f = _bounds(points).inflate(margin + gap);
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
          () => Path()..addPolygon(outlines[i]!.first, false),
          clips[i].$2,
        ),
    ], Rect.fromLTRB(middle.left, f.top, middle.right, f.bottom));
  }

  /// The whole edge, for what is not drawn in parts (a soft shadow, a clip):
  /// made when first asked for, as most pieces never draw it, and on the web
  /// even asking a path for its bounds builds it in the engine.
  late final Path whole = _whole();
  final Path Function() _whole;

  /// Whole paper, a rectangle; null for a piece drawn whole.
  final Rect? middle;

  final List<DeckleBand> bands;

  /// The strip down through the middle, clipped to with the sides' strip
  /// across ([DeckleBand.within]).
  final Rect? _by;

  /// These parts moved by [offset] (a piece on its way between two places).
  DeckleParts shift(Offset offset) => DeckleParts._(
    () => whole.shift(offset),
    middle?.shift(offset),
    [for (final band in bands) band.shift(offset)],
    _by?.shift(offset),
  );

  /// Paints [draw] once for each part, clipped hard to it: the middle with
  /// no outline (`fill` null: a rectangle will do), each band with its own
  /// (`fill` closed, `line` open, the edge line's). A piece drawn whole is
  /// one part, its outline [whole] for both. The canvas is saved round each,
  /// so [draw] may clip.
  void paint(
    Canvas canvas,
    void Function(Path? fill, Path Function()? line) draw,
  ) {
    final middle = this.middle;
    canvas.save();
    if (middle == null) {
      draw(whole, () => whole);
      canvas.restore();
      return;
    }
    canvas.clipRect(bands[1].within!, doAntiAlias: false);
    canvas.clipRect(_by ?? middle, doAntiAlias: false);
    draw(null, null);
    canvas.restore();
    for (final band in bands) {
      canvas.save();
      if (band.within case final within?) {
        canvas.clipRect(within, doAntiAlias: false);
      }
      canvas.clipRect(band.clip, doAntiAlias: false);
      draw(band.fill, () => band.line);
      canvas.restore();
    }
  }

  /// The runs of the closed polygon [points] whose sides [touch] (given the
  /// side's lowest and highest y), each as its points in order; null when
  /// every side does.
  static List<List<Offset>>? _runs(
    List<Offset> points,
    bool Function(double lo, double hi) touch,
  ) {
    final n = points.length;
    bool on(int i) {
      final (a, b) = (points[i % n].dy, points[(i + 1) % n].dy);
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

  /// What `Path.getBounds` says of the polygon, without making the path: in
  /// single precision, as a path keeps its points.
  static Rect _bounds(List<Offset> points) {
    var (left, top) = (points.first.dx, points.first.dy);
    var (right, bottom) = (left, top);
    for (final p in points) {
      left = math.min(left, p.dx);
      top = math.min(top, p.dy);
      right = math.max(right, p.dx);
      bottom = math.max(bottom, p.dy);
    }
    final f = Float32List.fromList([left, top, right, bottom]);
    return Rect.fromLTRB(f[0], f[1], f[2], f[3]);
  }

  static double _meanX(List<Offset> run) =>
      run.fold(0.0, (sum, p) => sum + p.dx) / run.length;

  static Path _closed(List<List<Offset>> runs) =>
      Path()..addPolygon([for (final run in runs) ...run], true);
}

/// One band of a torn piece ([DeckleParts]): the strip it is clipped to
/// ([clip], and [within] for a side: the strip across by the middle), the
/// paper's outline there ([fill], closed) and the edge line's ([line], open;
/// made when first asked for: a shadow's copy of the edge has no line).
class DeckleBand {
  DeckleBand(this.clip, this.fill, this._line, [this.within]);

  final Rect clip;
  final Path fill;
  late final Path line = _line();
  final Path Function() _line;
  final Rect? within;

  DeckleBand shift(Offset offset) => DeckleBand(
    clip.shift(offset),
    fill.shift(offset),
    () => line.shift(offset),
    within?.shift(offset),
  );
}
