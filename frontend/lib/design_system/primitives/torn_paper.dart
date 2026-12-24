import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'deckle.dart';

part 'torn_paper_ready.dart';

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
/// in-between paper is a plain [ShapeDecoration] ([ShapeDecoration.lerp]),
/// never kept.
///
/// Where it pays ([ReadyPapers.on]) a piece that holds still becomes an
/// image, and stays that one image wherever it is moved, turned or scaled
/// until it rests again. Only the paper is in it: its fill, grain, edge and
/// shadow, never what lies on it (no child, no words, no face).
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
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _TornPaperPainter(
    this,
    super.createBoxPainter(onChanged ?? () {}),
    onChanged,
  );
}

class _TornPaperPainter extends BoxPainter {
  _TornPaperPainter(this._decoration, this._paper, super.onChanged);

  final TornPaper _decoration;
  final BoxPainter _paper;

  /// Where it was last painted, and its drawing there if one was kept. The
  /// size is kept as given: read back off the rect it is a hair off.
  Rect? _at;
  Size? _size;
  ui.Picture? _picture;

  /// Its image, once made ([ReadyPapers]).
  _ReadyPaper? _ready;

  /// Its image went for a newer one's sake: it stays strokes.
  bool _gaveWay = false;

  /// The box it paints, and where that lay on the glass when last looked at.
  RenderBox? _box;
  Matrix4? _seenAt;

  VoidCallback get _repaint => onChanged!;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    if (!TornPaper.keeps) {
      _draw(canvas, offset, configuration);
      return;
    }
    final size = configuration.size!;
    final ready = _ready;
    if (ready != null) {
      if (ready.size == size) {
        ready.paint(canvas, offset);
        return;
      }
      _letImageGo();
    }
    final rect = offset & size;
    final moved = _at != null && _at != rect;
    _at = rect;
    _size = size;
    if (moved) _seenAt = null;
    if (ReadyPapers.on && !_gaveWay && onChanged != null) {
      ReadyPapers._wait(this);
    }
    if (moved) {
      _letGo();
      _draw(canvas, offset, configuration);
      return;
    }
    canvas.drawPicture(_picture ??= _record(offset, configuration));
  }

  void _draw(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    TornPaper.drawnCount++;
    _paper.paint(canvas, offset, configuration);
  }

  ui.Picture _record(Offset offset, ImageConfiguration configuration) {
    final recorder = ui.PictureRecorder();
    _draw(Canvas(recorder), offset, configuration);
    final picture = recorder.endRecording();
    assert(TornPaper.kept.add(picture));
    return picture;
  }

  /// From its box to the device's pixels; null for a box that is not (or no
  /// longer) laid out on a screen.
  Matrix4? _place() {
    final box = _box;
    if (box == null || !box.attached || !box.hasSize) return null;
    final root = box.owner?.rootNode;
    if (root is! RenderView) return null;
    final ratio = root.configuration.devicePixelRatio;
    return Matrix4.diagonal3Values(ratio, ratio, 1)
      ..multiply(box.getTransformTo(null));
  }

  _ReadyPaper? _makeReady(Matrix4 at) {
    final (offset, size) = (_at!.topLeft, _size!);
    final drawing = _picture ??= _record(
      offset,
      ImageConfiguration(size: size),
    );
    final ready = _ReadyPaper.of(drawing, _decoration, offset, size, at);
    if (ready == null) return null;
    _ready?.image.dispose();
    _ready = ready;
    _letGo();
    _repaint();
    return ready;
  }

  void _backToStrokes() {
    _gaveWay = true;
    _ready?.image.dispose();
    _ready = null;
    _repaint();
  }

  void _letImageGo() {
    ReadyPapers._forget(this);
    _ready?.image.dispose();
    _ready = null;
    _seenAt = null;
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
    _letImageGo();
    _letGo();
    _paper.dispose();
    super.dispose();
  }
}
