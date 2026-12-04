import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The parts one screen marks (`ChangePart`), told to its `PartedScreen`.
class PartRoll {
  final _marks = <RenderPartMark>{};

  /// The marks laid out on the screen now.
  Iterable<RenderPartMark> get marks => _marks;

  bool holds(RenderPartMark mark) => _marks.contains(mark);

  /// Leaving: by when each of its parts has gone, by name, on the change's
  /// clock. A part of the arriving screen stands no earlier.
  final gone = <Object, double>{};
}

/// Where a part of a screen stands, and its kept face ([child], a layer of
/// its own) and plain paper back, for `PartedScreen` to move.
class PartMark extends SingleChildRenderObjectWidget {
  const PartMark({
    super.key,
    required this.name,
    this.outline,
    this.roll,
    super.child,
  });

  final Object name;
  final ShapeBorder? outline;
  final PartRoll? roll;

  @override
  RenderPartMark createRenderObject(BuildContext context) =>
      RenderPartMark(name, roll)..outline = outline;

  @override
  void updateRenderObject(BuildContext context, RenderPartMark renderObject) =>
      renderObject
        ..name = name
        ..roll = roll
        ..outline = outline;
}

/// The render side of [PartMark]. While its screen's change moves it, it
/// is [apart]: drawn by the screen, not where it stands.
class RenderPartMark extends RenderProxyBox {
  RenderPartMark(this.name, this._roll);

  Object name;
  ShapeBorder? outline;
  PartRoll? _roll;

  set roll(PartRoll? roll) {
    if (roll == _roll) return;
    if (attached) _roll?._marks.remove(this);
    _roll = roll;
    if (attached) _roll?._marks.add(this);
  }

  bool _apart = false;
  set apart(bool apart) {
    if (apart == _apart) return;
    _apart = apart;
    markNeedsPaint();
  }

  final _back = LayerHandle<PictureLayer>();
  Object? _backKey;

  /// Its paper back, drawn once at its size and kept: [fill] inside its
  /// outline ([outline], else [fallback]), [edge] round it.
  PictureLayer back(
    ShapeBorder fallback,
    Color fill,
    Color edge,
    double width,
  ) {
    final shape = outline ?? fallback;
    final key = (size, shape, fill, edge, width);
    final kept = _back.layer;
    if (kept != null && key == _backKey) return kept;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final path = shape.getOuterPath((Offset.zero & size).deflate(width / 2));
    canvas.drawPath(path, Paint()..color = fill);
    if (width > 0) {
      canvas.drawPath(
        path,
        Paint()
          ..color = edge
          ..style = PaintingStyle.stroke
          ..strokeWidth = width,
      );
    }
    _backKey = key;
    return _back.layer = PictureLayer(Offset.zero & size)
      ..picture = recorder.endRecording();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _roll?._marks.add(this);
  }

  @override
  void detach() {
    _roll?._marks.remove(this);
    _apart = false;
    super.detach();
  }

  @override
  void dispose() {
    _back.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_apart) super.paint(context, offset);
  }
}
