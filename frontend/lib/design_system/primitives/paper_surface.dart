import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../core/perf/perf_env.dart';

/// A mounted decoration can keep its paint as pixels. Skwasm still replays
/// every path of a retained Picture while composing an unrelated animation.
/// Its Picture.toImageSync creates a deferred image on the drawing thread.
/// CanvasKit's implementation reads pixels back on the page thread, so keep
/// the original vector drawing there and on native platforms.
///
/// Only the paper goes in a surface. No text, controls or card contents.
/// An oversized drawing, or one discarded under pressure, can always be
/// painted directly from the owner's original Picture.
class PaperSurface {
  PaperSurface._(this._bounds, this._ratio)
    : _place = Rect.fromLTWH(
        _bounds.left / _ratio,
        _bounds.top / _ratio,
        _bounds.width / _ratio,
        _bounds.height / _ratio,
      );

  @visibleForTesting
  static bool enabled = kIsWasm;

  /// How many RGBA pixels all mounted paper may keep together, both screens
  /// during a transition. No store of past screens or sizes. First come, first
  /// served: a paper there is no room for is drawn as shapes, and never takes
  /// the place of one that is kept, so papers on one screen cannot push each
  /// other out in turns.
  @visibleForTesting
  static int limit = limitFor(deviceMemoryGb());

  /// 48 MiB held every paper of a game on the screens measured: 31 at most at
  /// 411 x 915 and 2.625, 43 at 430 x 932 and 3, both at nightfall. At 412 x 915
  /// and 3.5 a few pictures of a game still have a paper refused. A ceiling: a
  /// screen keeps only what it shows. 12 MiB on a phone with less than 4 GB of
  /// memory, or where the browser does not say.
  @visibleForTesting
  static int limitFor(double? memoryGb) =>
      (memoryGb != null && memoryGb >= 4 ? 12 : 3) * 1024 * 1024;

  static int _pixels = 0;
  static final _live = <PaperSurface>{};
  static int _generation = 0;

  @visibleForTesting
  static int get pixels => _pixels;

  static void forget() {
    // Also cancel requests that never acquired an image.
    _generation++;
    for (final surface in _live.toList()) {
      surface.dispose();
    }
  }

  static PaperSurface? plan(Rect bounds, double ratio) {
    if (!enabled ||
        !bounds.isFinite ||
        bounds.isEmpty ||
        !ratio.isFinite ||
        ratio < 1) {
      return null;
    }
    // Snap the outer limits out to device pixels. Leave the edge itself
    // at its original fractional position inside the drawing.
    final left = (bounds.left * ratio).floorToDouble();
    final top = (bounds.top * ratio).floorToDouble();
    final width = (bounds.right * ratio - left).ceil();
    final height = (bounds.bottom * ratio - top).ceil();
    if (width > 4096 || height > 4096 || width * height > limit) {
      return null;
    }
    return PaperSurface._(
      Rect.fromLTWH(left, top, width.toDouble(), height.toDouble()),
      ratio,
    );
  }

  final Rect _bounds;
  final double _ratio;
  final Rect _place;
  int? _planned = _generation;

  /// Thrown away ([forget], [dispose]): it will never draw again.
  bool get forgotten => _planned != _generation;

  ui.Image? _image;

  // During a transition, the outgoing screen can still own most of the
  // budget. Try again on an ordinary paint, without requesting any frames.
  ui.Image? _make(ui.Picture picture) {
    final width = _bounds.width.toInt();
    final height = _bounds.height.toInt();
    if (forgotten || _pixels + width * height > limit) {
      return null;
    }
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..translate(-_bounds.left, -_bounds.top)
      ..scale(_ratio)
      ..drawPicture(picture);
    final scaled = recorder.endRecording();
    try {
      final image = scaled.toImageSync(width, height);
      _live.add(this);
      _pixels += width * height;
      return image;
    } finally {
      scaled.dispose();
    }
  }

  static final _paint = Paint()..filterQuality = FilterQuality.low;

  bool draw(Canvas canvas, ui.Picture picture) {
    final image = _image ??= _make(picture);
    if (image == null) return false;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      _place,
      _paint,
    );
    return true;
  }

  void dispose() {
    _planned = null;
    release();
  }

  /// Return the pixels while this drawing is idle. A later draw can reuse
  /// the plan unless memory pressure has since invalidated it.
  void release() {
    final image = _image;
    if (image == null) return;
    _live.remove(this);
    _pixels -= image.width * image.height;
    _image = null;
    image.dispose();
  }
}
