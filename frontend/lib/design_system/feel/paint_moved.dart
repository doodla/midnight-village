import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Draws its [child] moved by [by] and grown by [grow] of its size about its
/// middle, both times [at], by paint alone: a tick builds nothing and lays
/// nothing out. A touch and a screen reader find it where it is drawn, as with
/// a [Transform].
///
/// A `ScaleTransition`, a `SlideTransition` or an `AnimatedBuilder` rebuilds
/// on every tick. Under a `LayoutBuilder` a rebuild lays that builder out
/// again, and what is laid out is painted again: the whole layer the builder
/// is on, outside any [RepaintBoundary] round the moving part. So a part that
/// moves for long, or beside much paper, moves with this.
class PaintMoved extends SingleChildRenderObjectWidget {
  const PaintMoved({
    super.key,
    required this.at,
    this.by = Offset.zero,
    this.grow = 0,
    super.child,
  });

  final Animation<double> at;
  final Offset by;
  final double grow;

  @override
  RenderPaintMoved createRenderObject(BuildContext context) =>
      RenderPaintMoved(at: at, by: by, grow: grow);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderPaintMoved renderObject,
  ) => renderObject
    ..at = at
    ..by = by
    ..grow = grow;
}

/// [PaintMoved]'s render object: it repaints when [at] moves, and only then.
class RenderPaintMoved extends RenderProxyBox {
  RenderPaintMoved({
    required Animation<double> at,
    required Offset by,
    required double grow,
  }) : _at = at,
       _by = by,
       _grow = grow,
       _seen = at.value;

  Animation<double> _at;
  set at(Animation<double> value) {
    if (value == _at) return;
    if (attached) _at.removeListener(_tick);
    _at = value;
    if (attached) _at.addListener(_tick);
    _seen = value.value;
    _redraw();
  }

  Offset _by;
  set by(Offset value) {
    if (value == _by) return;
    _by = value;
    _redraw();
  }

  double _grow;
  set grow(double value) {
    if (value == _grow) return;
    _grow = value;
    _redraw();
  }

  /// The value of [at] it last asked to be drawn for: a tick that changes
  /// nothing (a card waiting its turn in the wave) paints nothing.
  double _seen;

  void _tick() {
    final value = _at.value;
    if (value == _seen) return;
    _seen = value;
    _redraw();
  }

  // With no screen reader on, the semantics call returns at once.
  void _redraw() {
    markNeedsPaint();
    if (foundWhereDrawn) markNeedsSemanticsUpdate();
  }

  final _layer = LayerHandle<TransformLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _at.addListener(_tick);
    // It may have moved while this was off the tree.
    _tick();
  }

  @override
  void detach() {
    _at.removeListener(_tick);
    super.detach();
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
  }

  /// How far it is moved now, as a share of the whole way.
  @protected
  double get share => _at.value;

  /// Where the child is drawn now: null where it rests.
  @protected
  Matrix4? get moved {
    final share = this.share;
    if (share == 0 || (_by == Offset.zero && _grow == 0)) return null;
    final centre = size.center(Offset.zero);
    final scale = 1 + _grow * share;
    final to = centre + _by * share;
    return Matrix4.translationValues(to.dx, to.dy, 0)
      ..multiply(Matrix4.diagonal3Values(scale, scale, 1))
      ..multiply(Matrix4.translationValues(-centre.dx, -centre.dy, 0));
  }

  /// Whether a touch and a screen reader find the child where it is drawn,
  /// not where it rests.
  @protected
  bool get foundWhereDrawn => true;

  // As `RenderTransform`: the child may be drawn outside this box's own size.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      foundWhereDrawn
      ? hitTestChildren(result, position: position)
      : super.hitTest(result, position: position);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintTransform(
        transform: foundWhereDrawn ? moved : null,
        position: position,
        hitTest: (result, position) =>
            super.hitTestChildren(result, position: position),
      );

  /// The child is placed where it is drawn (an overlay that follows it, a
  /// test that reads where it is).
  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (moved case final moved?) transform.multiply(moved);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final moved = this.moved;
    if (moved == null) {
      _layer.layer = null;
      context.paintChild(child, offset);
      return;
    }
    _layer.layer = context.pushTransform(
      needsCompositing,
      offset,
      moved,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: _layer.layer,
    );
  }
}
