part of 'sky_stage.dart';

/// [child], [size] big and drawn once on its own layer, moved where [at]
/// says for the clock's value: a frame moves it and paints nothing again.
class _Drift extends SingleChildRenderObjectWidget {
  _Drift({
    required this.clock,
    required this.size,
    required this.at,
    required Widget child,
  }) : super(
         child: SizedBox.fromSize(size: size, child: child),
       );

  final Animation<double> clock;
  final Size size;
  final Matrix4 Function(double t) at;

  @override
  _RenderDrift createRenderObject(BuildContext context) =>
      _RenderDrift(clock, at);

  @override
  void updateRenderObject(BuildContext context, _RenderDrift renderObject) {
    renderObject
      ..clock = clock
      ..at = at;
  }
}

class _RenderDrift extends RenderProxyBox {
  _RenderDrift(this._clock, this._at);

  Animation<double> _clock;
  set clock(Animation<double> clock) {
    if (clock == _clock) return;
    if (attached) _clock.removeListener(markNeedsCompositedLayerUpdate);
    _clock = clock;
    if (attached) _clock.addListener(markNeedsCompositedLayerUpdate);
    markNeedsCompositedLayerUpdate();
  }

  Matrix4 Function(double t) _at;
  set at(Matrix4 Function(double t) at) {
    _at = at;
    markNeedsCompositedLayerUpdate();
  }

  // The transform itself is the boundary. A tick changes just this layer,
  // leaving both the stage around it and the picture in it intact.
  @override
  bool get isRepaintBoundary => true;

  // The layer records the whole picture in local coordinates. A later
  // transform can bring parts outside the stage into view.
  @override
  Rect get paintBounds => child!.paintBounds;

  @override
  TransformLayer updateCompositedLayer({
    required covariant TransformLayer? oldLayer,
  }) => (oldLayer ?? TransformLayer())..transform = _at(_clock.value);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _clock.addListener(markNeedsCompositedLayerUpdate);
    // The clock may have stopped at a new position while this layer was
    // detached. No further tick would bring its transform up to date.
    markNeedsCompositedLayerUpdate();
  }

  @override
  void detach() {
    _clock.removeListener(markNeedsCompositedLayerUpdate);
    super.detach();
  }

  @override
  void performLayout() {
    child!.layout(const BoxConstraints(), parentUsesSize: true);
    size = constraints.biggest;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      false;

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(_at(_clock.value));
  }
}
