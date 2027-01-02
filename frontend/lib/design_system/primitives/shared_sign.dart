import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'paper_surface.dart';

/// Draws a small still sign that many places show at once.
abstract class SignPainter extends CustomPainter {
  const SignPainter();

  /// Everything but the size that tells two drawings apart: two painters of
  /// one class with an equal look draw the same.
  Object get look;

  /// How far it draws, its shadow with it, at [size].
  Rect reach(Size size);

  @override
  bool shouldRepaint(SignPainter old) => old.look != look;
}

/// A small still sign, shown from one finished picture by every place that has
/// it: in a browser a sign painted as shapes is built from them again in every
/// picture of whatever moves beside it, once for each player who wears it.
///
/// One picture is held per painter, look, size and pixel ratio, and goes with
/// the last sign that shows it. It is drawn where the sign lies, turned or
/// between two dots too, and its edges are then up to a dot softer. Its memory
/// is [PaperSurface]'s, and so is the rule of where pictures are kept at all.
/// Elsewhere, and where there is no room, it is drawn from its shapes until it
/// is painted again. Not for a look or size that is animated: each step would
/// be a picture.
class SharedSign extends CustomPaint {
  const SharedSign({
    super.key,
    required SignPainter super.painter,
    required super.size,
  });

  /// How many pictures are held now.
  @visibleForTesting
  static int get held => _Shared._all.length;

  @override
  RenderCustomPaint createRenderObject(BuildContext context) =>
      _RenderSharedSign(painter: painter, preferredSize: size)
        ..ratio = MediaQuery.devicePixelRatioOf(context);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderCustomPaint renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _RenderSharedSign).ratio = MediaQuery.devicePixelRatioOf(
      context,
    );
  }
}

/// A drawing held once for all who show it, whatever its key stands for.
class _Shared {
  _Shared(this.key, this.surface, this.picture);

  static final _all = <Object, _Shared>{};

  /// The drawing of [key], made by [paint] inside [reach] if none shows it yet;
  /// null where none are kept. Whoever takes it gives it back with [leave].
  static _Shared? take(
    Object key,
    Rect reach,
    double ratio,
    void Function(Canvas) paint,
  ) {
    // On a coarse screen a dot is too much to lose: the hourglass's waist goes.
    if (ratio < 2) return null;
    var shared = _all[key];
    if (shared == null || shared.surface.forgotten) {
      // A clear dot all round, or an edge between two dots would look cut.
      final surface = PaperSurface.plan(reach.inflate(1 / ratio), ratio);
      if (surface == null) return null;
      final recorder = ui.PictureRecorder();
      paint(Canvas(recorder));
      shared = _all[key] = _Shared(key, surface, recorder.endRecording());
    }
    return shared..shownBy += 1;
  }

  final Object key;
  final PaperSurface surface;
  final ui.Picture picture;
  var shownBy = 0;

  void leave() {
    if (--shownBy > 0) return;
    if (_all[key] == this) _all.remove(key);
    surface.dispose();
    picture.dispose();
  }
}

class _RenderSharedSign extends RenderCustomPaint {
  _RenderSharedSign({super.painter, required super.preferredSize});

  _Shared? _shared;

  double _ratio = 1;
  set ratio(double value) {
    if (value == _ratio) return;
    _ratio = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final painter = this.painter! as SignPainter;
    final key = (painter.runtimeType, painter.look, size, _ratio);
    if (_shared?.key != key || _shared!.surface.forgotten) {
      _shared?.leave();
      _shared = _Shared.take(
        key,
        painter.reach(size),
        _ratio,
        (canvas) => painter.paint(canvas, size),
      );
    }
    final canvas = context.canvas
      ..save()
      ..translate(offset.dx, offset.dy);
    final shown = _shared?.surface.draw(canvas, _shared!.picture) ?? false;
    canvas.restore();
    if (!shown) super.paint(context, offset);
  }

  @override
  void detach() {
    _shared?.leave();
    _shared = null;
    super.detach();
    // Put back elsewhere, it takes its picture again.
    markNeedsPaint();
  }
}
