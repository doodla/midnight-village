import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';

import 'deckle.dart';

/// A piece of torn paper as a decoration: its fill, its shadows and its
/// [DeckleBorder], drawn once where it lies and shown again from that
/// drawing (a [ui.Picture]) whenever something round it repaints. On the web
/// every path is built again and every call sent again on each frame, about
/// a hundred of them a piece; a kept piece is one call.
///
/// The drawing holds the very same calls at the very same place, so the
/// pixels are the same (`torn_paper_test.dart`). A box holds at most one per
/// decoration it paints, for as long as it is on screen with it. Two boxes
/// with the same paper at the same rect hold the same one, as does a box
/// that takes another's place within a frame (`shared_paper_test.dart`); the
/// same size elsewhere is drawn anew, since a moved drawing rounds its edge
/// pixels another way. A drawing no box holds is freed when the frame ends.
/// It has no words on it: a paper is its colour, edge and shadows. A piece on
/// its way (its rect is not the one it was last painted at: a scroll) is
/// drawn straight and keeps nothing until it holds still; a press's
/// in-between paper is a plain [ShapeDecoration] ([ShapeDecoration.lerp]),
/// never kept.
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

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _TornPaperPainter(this, super.createBoxPainter(onChanged ?? () {}));
}

class _TornPaperPainter extends BoxPainter {
  _TornPaperPainter(this._decoration, this._paper);

  final TornPaper _decoration;
  final BoxPainter _paper;

  /// Where it was last painted, and its drawing there if one was kept.
  Rect? _at;
  _Kept? _kept;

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
    final kept = _kept ??= _Kept.of((
      _decoration,
      rect,
    ), () => _record(offset, configuration));
    canvas.drawPicture(kept.picture);
  }

  void _draw(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    TornPaper.drawnCount++;
    _paper.paint(canvas, offset, configuration);
  }

  ui.Picture _record(Offset offset, ImageConfiguration configuration) {
    final recorder = ui.PictureRecorder();
    _draw(Canvas(recorder), offset, configuration);
    return recorder.endRecording();
  }

  void _letGo() {
    _kept?.letGo();
    _kept = null;
  }

  @override
  void dispose() {
    _letGo();
    _paper.dispose();
    super.dispose();
  }
}

/// A drawing and how many painters hold it, found by all that moves a pixel
/// of it: the paper and where it lies.
class _Kept {
  _Kept(this._key, this.picture);

  final (TornPaper, Rect) _key;
  final ui.Picture picture;
  int _holders = 0;

  /// As many as there are different papers on screen, never more.
  static final _all = <(TornPaper, Rect), _Kept>{};

  static _Kept of((TornPaper, Rect) key, ui.Picture Function() record) {
    var kept = _all[key];
    if (kept == null) {
      kept = _all[key] = _Kept(key, record());
      assert(TornPaper.kept.add(kept.picture));
    }
    kept._holders++;
    return kept;
  }

  /// Within a frame it stays until the frame's end: a box that moves in the
  /// tree lets go before it, or the one in its place, paints there again.
  void letGo() {
    if (--_holders > 0) return;
    final scheduler = SchedulerBinding.instance;
    switch (scheduler.schedulerPhase) {
      case SchedulerPhase.idle || SchedulerPhase.postFrameCallbacks:
        _free();
      case _:
        scheduler.addPostFrameCallback((_) => _free());
    }
  }

  void _free() {
    if (_holders > 0 || !identical(_all[_key], this)) return;
    _all.remove(_key);
    assert(TornPaper.kept.remove(picture));
    picture.dispose();
  }
}
