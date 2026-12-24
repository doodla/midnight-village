part of 'torn_paper.dart';

/// One piece of torn paper as an image, made on whole device pixels for the
/// place, turn and scale it stood at ([_at]: from its box to the glass).
class _ReadyPaper {
  _ReadyPaper._(this.image, this.size, this._at, this._corner, this._toBox);

  /// The image of [drawing], which was recorded for a box at [offset]; null
  /// where it cannot be one (a piece seen aslant, a flat one, one larger
  /// than [ReadyPapers.largest]).
  static _ReadyPaper? of(
    ui.Picture drawing,
    TornPaper paper,
    Offset offset,
    Size size,
    Matrix4 at,
  ) {
    final box = reachOf(paper, size);
    final m = at.storage;
    if (m[3] != 0 || m[7] != 0 || m[15] != 1 || !box.isFinite) return null;
    final back = Matrix4.tryInvert(at);
    if (back == null) return null;
    final glass = MatrixUtils.transformRect(at, box);
    final left = glass.left.floorToDouble(), top = glass.top.floorToDouble();
    final width = (glass.right - left).ceil();
    final height = (glass.bottom - top).ceil();
    if (width <= 0 || height <= 0) return null;
    if (width * height * 4 > ReadyPapers.largest) return null;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..translate(-left, -top)
      ..transform(at.storage)
      ..translate(-offset.dx, -offset.dy)
      ..drawPicture(drawing);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    picture.dispose();
    return _ReadyPaper._(
      image,
      size,
      at,
      Offset(left, top),
      back..translateByDouble(left, top, 0, 1),
    );
  }

  /// How far [paper] in a box of [size] may leave a mark, in the box's own
  /// measure: its edge line and the shadows, a blur to three of its widths.
  static Rect reachOf(TornPaper paper, Size size) {
    final rect = Offset.zero & size;
    final line = (paper.shape as DeckleBorder).side.width;
    var reach = rect.inflate(line + 1);
    for (final shadow in paper.shadows ?? const <BoxShadow>[]) {
      reach = reach.expandToInclude(
        rect
            .shift(shadow.offset)
            .inflate(shadow.spreadRadius + 3 * shadow.blurSigma + 1),
      );
    }
    return reach;
  }

  final ui.Image image;
  final Size size;
  final Matrix4 _at;
  final Offset _corner;
  final Matrix4 _toBox;

  int get bytes => image.width * image.height * 4;

  /// Whether a box that lies at [at] shows this image pixel on pixel: it was
  /// moved by whole pixels, not turned or scaled.
  bool fits(Matrix4 at) {
    final (was, now) = (_at.storage, at.storage);
    for (final i in const [0, 1, 4, 5]) {
      if ((was[i] - now[i]).abs() * size.longestSide > _hair) return false;
    }
    bool whole(double by) => (by - by.roundToDouble()).abs() <= _hair;
    return whole(now[12] - was[12]) && whole(now[13] - was[13]);
  }

  /// A thirty-second of a pixel: an edge moved by it changes by 8 of 255.
  static const _hair = 1 / 32;

  void paint(Canvas canvas, Offset offset) {
    canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..transform(_toBox.storage)
      ..drawImage(image, Offset.zero, _smooth)
      ..restore();
  }

  /// Exact pixel on pixel; smooth while the piece is on its way.
  static final _smooth = Paint()..filterQuality = FilterQuality.low;

  @override
  String toString() => 'ready paper $size at $_corner, $bytes bytes';
}

/// The images of all torn paper on screen, and when they are made: a few a
/// frame, only of pieces that hold still, their strokes shown until then.
///
/// An image belongs to the painter of its box and is let go with it. All
/// together they hold at most [most] bytes: past that the oldest goes back
/// to strokes.
abstract final class ReadyPapers {
  /// Whether paper is made ready at all. Only in the web build that draws on
  /// a thread of its own (WebAssembly): there every frame draws every stroke
  /// again. The JavaScript build reads each new image back pixel by pixel on
  /// the page's own thread, and the phone apps keep their drawings by
  /// themselves; neither was measured.
  static const _pays = bool.fromEnvironment('dart.tool.dart2wasm');

  static bool on = _pays;

  static const most = 16 * 1024 * 1024;
  static const largest = most ~/ 4;

  /// How much is made in one frame: pieces, and pixels past which no other
  /// is begun.
  static const perFrame = 4;
  static const _pixelsPerFrame = 400 * 1000;

  static final _waiting = <_TornPaperPainter>{};
  static final _held = <_TornPaperPainter>{};
  static var _watching = false;
  static var _newcomers = false;
  static var _turn = 0;

  @visibleForTesting
  static int madeCount = 0;
  @visibleForTesting
  static int get waiting => _waiting.length;
  @visibleForTesting
  static List<ui.Image> get images => [for (final p in _held) p._ready!.image];
  @visibleForTesting
  static List<TornPaper> get papers => [for (final p in _held) p._decoration];
  static int get bytes => _held.fold(0, (sum, p) => sum + p._ready!.bytes);

  static void _wait(_TornPaperPainter piece) {
    if (_waiting.add(piece)) _newcomers = true;
    _watch(now: true);
  }

  static void _forget(_TornPaperPainter piece) {
    _waiting.remove(piece);
    _held.remove(piece);
  }

  static void _watch({bool now = false}) {
    final scheduler = SchedulerBinding.instance;
    if (!_watching) {
      _watching = true;
      scheduler.addPostFrameCallback(_look, debugLabel: 'ReadyPapers');
    }
    if (now) scheduler.scheduleFrame();
  }

  static void _look(Duration _) {
    _watching = false;
    if (_waiting.isEmpty && _held.isEmpty) return;
    if (_newcomers) {
      // A screen is still coming in: its first frames are its own.
      _newcomers = false;
    } else {
      _findBoxes();
      _make();
      _lookOver();
    }
    _watch(now: _waiting.isNotEmpty);
  }

  /// The boxes of the pieces that wait, each found by the callback it gave
  /// its painter (a method of one box equals itself and no other's).
  static void _findBoxes() {
    final lost = <VoidCallback, List<_TornPaperPainter>>{};
    for (final piece in _waiting) {
      if (piece._box == null) (lost[piece._repaint] ??= []).add(piece);
    }
    if (lost.isEmpty) return;
    void visit(RenderObject o) {
      if (o is RenderBox) {
        for (final piece in lost[o.markNeedsPaint] ?? const []) {
          piece._box = o;
        }
      }
      o.visitChildren(visit);
    }

    RendererBinding.instance.renderViews.forEach(visit);
    _waiting.removeWhere((piece) => piece._box == null);
  }

  static void _make() {
    var (made, pixels) = (0, 0);
    for (final piece in _waiting.toList()) {
      if (made >= perFrame || pixels >= _pixelsPerFrame) return;
      final at = piece._place();
      final still = at != null && at == piece._seenAt;
      piece._seenAt = at;
      if (at == null) {
        _waiting.remove(piece);
        continue;
      }
      if (!still) continue;
      _waiting.remove(piece);
      final ready = piece._makeReady(at);
      if (ready == null) {
        if (_held.remove(piece)) piece._backToStrokes();
        continue;
      }
      _held.remove(piece);
      _held.add(piece);
      madeCount++;
      made++;
      pixels += ready.bytes ~/ 4;
      _keepWithin();
    }
  }

  static void _keepWithin() {
    var now = bytes;
    while (now > most) {
      final oldest = _held.first;
      now -= oldest._ready!.bytes;
      _held.remove(oldest);
      oldest._backToStrokes();
    }
  }

  /// A ready piece that came to rest off its pixels (a scroll, a turn) waits
  /// for a new image, the old one shown until then: two are looked at each
  /// frame, all of them in the last frame of a movement.
  static void _lookOver() {
    if (_held.isEmpty) return;
    final held = _held.toList();
    final quiet = !SchedulerBinding.instance.hasScheduledFrame;
    final count = quiet ? held.length : math.min(2, held.length);
    for (var i = 0; i < count; i++) {
      final piece = held[_turn++ % held.length];
      final at = piece._place();
      if (at != null && !piece._ready!.fits(at)) _waiting.add(piece);
    }
  }
}
