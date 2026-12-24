import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'deckle.dart';

/// A piece of torn paper as a decoration: its fill, its shadows and its
/// [DeckleBorder], drawn once where it lies and shown again from that
/// drawing (a [ui.Picture]) whenever something round it repaints. On the web
/// every path is built again and every call sent again on each frame, about
/// a hundred of them a piece; a kept piece is one call.
///
/// The drawing holds the very same calls at the very same place, so the
/// pixels are the same (`torn_paper_test.dart`). A box holds at most one per
/// decoration it paints, for as long as it is on screen with it. A piece on
/// its way (its rect is not the one it was last painted at: a scroll) is
/// drawn straight and keeps nothing until it holds still; a press's
/// in-between paper is never kept.
class TornPaper extends ShapeDecoration {
  /// It takes no image: one may arrive after the first painting, and a kept
  /// drawing would never show it.
  const TornPaper({
    super.color,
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

  /// The drawings held now, listed only where asserts run: a release build
  /// has no such list.
  @visibleForTesting
  static final kept = <ui.Picture>{};

  void _paint(Canvas canvas, Rect rect) =>
      (shape as DeckleBorder).paintPaper(canvas, rect, color, shadows);

  @override
  ShapeDecoration? lerpFrom(Decoration? a, double t) =>
      _between(super.lerpFrom(a, t));

  @override
  ShapeDecoration? lerpTo(Decoration? b, double t) =>
      _between(super.lerpTo(b, t));

  static ShapeDecoration? _between(ShapeDecoration? d) => switch (d) {
    null || TornPaper() => d,
    ShapeDecoration(
      :final color,
      :final shadows,
      shape: final DeckleBorder shape,
      gradient: null,
      image: null,
    ) =>
      _PassingPaper(color: color, shadows: shadows, shape: shape),
    _ => d,
  };

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _TornPaperPainter(this);
}

/// The paper between two others, on its way from one to the other.
class _PassingPaper extends TornPaper {
  const _PassingPaper({super.color, super.shadows, required super.shape});

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _PassingPaperPainter(this);
}

class _PassingPaperPainter extends BoxPainter {
  _PassingPaperPainter(this._paper);

  final TornPaper _paper;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) =>
      _paper._paint(canvas, offset & configuration.size!);
}

class _TornPaperPainter extends BoxPainter {
  _TornPaperPainter(this._paper);

  final TornPaper _paper;

  /// Where it was last painted, and its drawing there if one was kept.
  Rect? _at;
  ui.Picture? _picture;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final rect = offset & configuration.size!;
    if (!TornPaper.keeps) {
      _draw(canvas, rect);
      return;
    }
    final moved = _at != null && _at != rect;
    _at = rect;
    if (moved) {
      _letGo();
      _draw(canvas, rect);
      return;
    }
    canvas.drawPicture(_picture ??= _record(rect));
  }

  void _draw(Canvas canvas, Rect rect) {
    TornPaper.drawnCount++;
    _paper._paint(canvas, rect);
  }

  ui.Picture _record(Rect rect) {
    final recorder = ui.PictureRecorder();
    _draw(Canvas(recorder), rect);
    final picture = recorder.endRecording();
    assert(TornPaper.kept.add(picture));
    return picture;
  }

  void _letGo() {
    final picture = _picture;
    if (picture == null) return;
    assert(TornPaper.kept.remove(picture));
    picture.dispose();
    _picture = null;
  }

  @override
  void dispose() {
    _letGo();
    super.dispose();
  }
}
