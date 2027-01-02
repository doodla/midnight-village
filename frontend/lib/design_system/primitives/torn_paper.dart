import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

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
/// decoration it paints, for as long as it is on screen with it. A piece on
/// its way (its rect is not the one it was last painted at: a scroll) is
/// drawn straight and keeps nothing until it holds still; a press's
/// in-between paper is a plain [ShapeDecoration] ([ShapeDecoration.lerp]),
/// never kept.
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
    if (painter is _TornPaperPainter) painter._surface?.release();
  }

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) {
    final copies = shadows;
    if (copies == null || copies.isEmpty) {
      return _TornPaperPainter(
        super.createBoxPainter(onChanged ?? () {}),
        edge: shape as DeckleBorder,
      );
    }
    if (copies.any(
      (s) =>
          s.blurRadius != 0 ||
          s.spreadRadius != 0 ||
          s.blurStyle != BlurStyle.normal,
    )) {
      return _TornPaperPainter(super.createBoxPainter(onChanged ?? () {}));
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
    );
  }
}

class _TornPaperPainter extends BoxPainter {
  _TornPaperPainter(this._paper, {this.edge, this.shadows = const []});

  final BoxPainter _paper;
  final DeckleBorder? edge;
  final List<(Offset, Paint)> shadows;

  /// Where it was last painted, and its drawing there if one was kept.
  Rect? _at;
  ui.Picture? _picture;
  PaperSurface? _surface;
  double? _ratio;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    if (!TornPaper.keeps) {
      _draw(canvas, offset, configuration);
      return;
    }
    final rect = offset & configuration.size!;
    final moved = _at != null && _at != rect;
    _at = rect;
    if (moved) {
      _letGo();
      _draw(canvas, offset, configuration);
      return;
    }
    final picture = _picture ??= _record(offset, configuration);
    final ratio = configuration.devicePixelRatio;
    if (ratio != _ratio) {
      _surface?.dispose();
      _surface = null;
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
    if (_surface?.draw(canvas, picture) != true) canvas.drawPicture(picture);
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

  void _letGo() {
    _surface?.dispose();
    _surface = null;
    _ratio = null;
    final picture = _picture;
    if (picture == null) return;
    assert(TornPaper.kept.remove(picture));
    picture.dispose();
    _picture = null;
  }

  @override
  void dispose() {
    _letGo();
    _paper.dispose();
    super.dispose();
  }
}
