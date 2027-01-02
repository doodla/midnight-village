import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';

import 'deckle.dart';
import 'paper_surface.dart';

/// A piece of torn paper as a decoration: its fill, its shadows and its
/// [DeckleBorder], drawn once where it lies and shown again from that
/// drawing (a [ui.Picture]) whenever something round it repaints. On the web
/// every path is built again and every call sent again on each frame, about
/// a hundred of them a piece; a kept piece is one call.
///
/// The drawing holds the same calls in the same place. Skwasm can reuse
/// its pixels too ([PaperSurface]). A box holds at most one drawing per
/// decoration it paints, for as long as it is on screen with it. A piece that
/// was still and takes another size is kept again at once. A piece on its way
/// (its rect is another in picture after picture: a scroll, a growing card) is
/// drawn straight and keeps nothing; the first picture that comes once it
/// holds still keeps it again, and none is asked for. A press's in-between
/// paper is a plain [ShapeDecoration] ([ShapeDecoration.lerp]), never kept.
class TornPaper extends ShapeDecoration {
  /// It takes no image: one may arrive after the first painting, and a kept
  /// drawing would never show it.
  const TornPaper({
    super.color,
    super.gradient,
    super.shadows,
    required DeckleBorder super.shape,
  });

  /// Off, every piece is drawn call by call each time, as a plain
  /// [ShapeDecoration] is: for tests that compare, or that read its calls
  /// (`drawnStraight`).
  @visibleForTesting
  static bool keeps = true;

  /// How many times a piece was drawn call by call since the app began.
  @visibleForTesting
  static int drawnCount = 0;

  /// Stands between a piece and the canvas of its kept drawing, for a test that
  /// counts the calls in it.
  @visibleForTesting
  static Canvas Function(Canvas)? watch;

  /// The drawings held now, listed only where asserts run: a release build
  /// has no such list.
  @visibleForTesting
  static final kept = <ui.Picture>{};

  /// A box with several states can keep a hidden state's recorded paths
  /// without reserving a second image while the box is at rest.
  static void releaseSurface(BoxPainter? painter) {
    if (painter is! _TornPaperPainter) return;
    painter._surface?.release();
    painter._cut = false;
  }

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) {
    final copies = shadows;
    if (copies == null || copies.isEmpty) {
      return _TornPaperPainter(
        super.createBoxPainter(onChanged ?? () {}),
        edge: shape as DeckleBorder,
        onChanged: onChanged,
      );
    }
    if (copies.any(
      (s) =>
          s.blurRadius != 0 ||
          s.spreadRadius != 0 ||
          s.blurStyle != BlurStyle.normal,
    )) {
      return _TornPaperPainter(
        super.createBoxPainter(onChanged ?? () {}),
        onChanged: onChanged,
      );
    }
    final face = ShapeDecoration(
      color: color,
      gradient: gradient,
      shape: shape,
    );
    return _TornPaperPainter(
      face.createBoxPainter(onChanged ?? () {}),
      edge: shape as DeckleBorder,
      shadows: [for (final s in copies) (s.offset, s.toPaint())],
      onChanged: onChanged,
    );
  }
}

class _TornPaperPainter extends BoxPainter {
  _TornPaperPainter(
    this._paper, {
    this.edge,
    this.shadows = const [],
    VoidCallback? onChanged,
  }) : super(onChanged);

  /// The pieces whose rect changed in the last picture. Only painting a piece
  /// again tells whether it has stopped, and nothing else need do that, so the
  /// next picture, whatever it is for, paints them all: one callback, which
  /// asks for no picture itself.
  static final _changed = <_TornPaperPainter>{};

  void _paintInNextPicture() {
    if (onChanged == null) return;
    if (_changed.isEmpty) {
      SchedulerBinding.instance.scheduleFrameCallback((_) {
        final pieces = _changed.toList();
        _changed.clear();
        for (final piece in pieces) {
          piece.onChanged!();
        }
      }, scheduleNewFrame: false);
    }
    _changed.add(this);
  }

  final BoxPainter _paper;
  final DeckleBorder? edge;
  final List<(Offset, Paint)> shadows;

  /// Where it was last painted, and its drawing there if one was kept.
  Rect? _at;
  var _moved = false;
  ui.Picture? _picture;
  PaperSurface? _surface;
  double? _ratio;

  /// Whether [_surface] was offered the drawing with one outline. Where it had
  /// no room for it, it is offered [_picture] from then on, which costs nothing
  /// to make again.
  var _cut = false;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    if (!TornPaper.keeps) {
      _draw(canvas, offset, configuration);
      return;
    }
    final rect = offset & configuration.size!;
    final (was, wasMoved) = (_at, _moved);
    _at = rect;
    _moved = was != null && was != rect;
    if (_moved) {
      _letGo();
      _paintInNextPicture();
      if (wasMoved || was!.size == rect.size) {
        _draw(canvas, offset, configuration);
        return;
      }
    }
    final picture = _picture ??= _record(offset, configuration);
    final ratio = configuration.devicePixelRatio;
    if (ratio != _ratio) {
      _surface?.dispose();
      _surface = null;
      _cut = false;
      _ratio = ratio;
      // Only flat offset copies have known bounds. A blurred or
      // spread shadow always uses the vector drawing.
      if (ratio != null && edge != null) {
        var bounds = rect;
        for (final (by, _) in shadows) {
          bounds = bounds.expandToInclude(rect.shift(by));
        }
        _surface = PaperSurface.plan(bounds.inflate(edge!.reach), ratio);
      }
    }
    final surface = _surface;
    if (surface == null) {
      canvas.drawPicture(picture);
      return;
    }
    var drawing = picture;
    if (!_cut && shadows.length > 1) {
      _cut = true;
      drawing = _recordCut(rect, ratio!, offset, configuration);
    }
    final shown = surface.draw(canvas, drawing);
    if (drawing != picture) drawing.dispose();
    if (!shown) canvas.drawPicture(picture);
  }

  void _draw(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    TornPaper.drawnCount++;
    // A paper shadow is a stack of flat copies of the same sheet. Use the
    // sheet's paths at each offset, in the original order and ink.
    if (edge case final shape?) {
      final rect = offset & configuration.size!;
      for (final (by, paint) in shadows) {
        canvas
          ..save()
          ..translate(by.dx, by.dy);
        shape.paintInterior(canvas, rect, paint);
        canvas.restore();
      }
    }
    _paper.paint(canvas, offset, configuration);
  }

  ui.Picture _record(Offset offset, ImageConfiguration configuration) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    _draw(TornPaper.watch?.call(canvas) ?? canvas, offset, configuration);
    final picture = recorder.endRecording();
    assert(TornPaper.kept.add(picture));
    return picture;
  }

  /// The same drawing for [_surface], made with less work: the outline is drawn
  /// once, in white, and every step of the shadow is that image in its own ink
  /// and place.
  ui.Picture _recordCut(
    Rect rect,
    double ratio,
    Offset offset,
    ImageConfiguration configuration,
  ) {
    Canvas watched(Canvas canvas) => TornPaper.watch?.call(canvas) ?? canvas;
    final room = rect.inflate(edge!.reach);
    final left = (room.left * ratio).floorToDouble();
    final top = (room.top * ratio).floorToDouble();
    final width = (room.right * ratio - left).ceil();
    final height = (room.bottom * ratio - top).ceil();

    final outlined = ui.PictureRecorder();
    final sheet = Canvas(outlined)
      ..translate(-left, -top)
      ..scale(ratio);
    edge!.paintInterior(
      watched(sheet),
      rect,
      Paint()..color = const Color(0xFFFFFFFF),
    );
    final outline = outlined.endRecording();
    final image = outline.toImageSync(width, height);
    outline.dispose();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final from = Offset.zero & Size(width.toDouble(), height.toDouble());
    final to = Offset(left, top) / ratio & from.size / ratio;
    for (final (by, paint) in shadows) {
      canvas.drawImageRect(
        image,
        from,
        to.shift(by),
        Paint()
          ..filterQuality = FilterQuality.low
          ..colorFilter = ColorFilter.mode(paint.color, BlendMode.srcIn),
      );
    }
    _paper.paint(watched(canvas), offset, configuration);
    image.dispose();
    return recorder.endRecording();
  }

  void _letGo() {
    _surface?.dispose();
    _surface = null;
    _cut = false;
    _ratio = null;
    final picture = _picture;
    if (picture == null) return;
    assert(TornPaper.kept.remove(picture));
    picture.dispose();
    _picture = null;
  }

  @override
  void dispose() {
    _changed.remove(this);
    _letGo();
    _paper.dispose();
    super.dispose();
  }
}
