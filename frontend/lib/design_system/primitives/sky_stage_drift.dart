part of 'sky_stage.dart';

/// What [_of] makes of [_clock] now, telling its listeners only when that
/// changes: what is drawn from it paints again only then.
class _Watch<T> extends Animation<T>
    with
        AnimationLazyListenerMixin,
        AnimationLocalListenersMixin,
        AnimationLocalStatusListenersMixin {
  _Watch(this._clock, this._of) : _value = _of(_clock.value);

  final Animation<double> _clock;
  final T Function(double t) _of;
  T _value;

  @override
  T get value => isListening ? _value : _of(_clock.value);

  @override
  AnimationStatus get status => _clock.status;

  void _tick() {
    final now = _of(_clock.value);
    if (now == _value) return;
    _value = now;
    notifyListeners();
  }

  @override
  void didStartListening() {
    _value = _of(_clock.value);
    _clock
      ..addListener(_tick)
      ..addStatusListener(notifyStatusListeners);
  }

  @override
  void didStopListening() {
    _clock
      ..removeListener(_tick)
      ..removeStatusListener(notifyStatusListeners);
  }
}

/// [child], [size] big and drawn once on its own layer, moved where [at]
/// says for the clock's value: a frame moves it and paints nothing again.
class _Drift extends SingleChildRenderObjectWidget {
  _Drift({
    required this.clock,
    required this.size,
    required this.at,
    required Widget child,
  }) : super(
         child: RepaintBoundary(
           child: SizedBox.fromSize(size: size, child: child),
         ),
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
    if (attached) _clock.removeListener(markNeedsPaint);
    _clock = clock;
    if (attached) _clock.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  Matrix4 Function(double t) _at;
  set at(Matrix4 Function(double t) at) {
    _at = at;
    markNeedsPaint();
  }

  final _layer = LayerHandle<TransformLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _clock.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _clock.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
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

  @override
  void paint(PaintingContext context, Offset offset) {
    _layer.layer = context.pushTransform(
      needsCompositing,
      offset,
      _at(_clock.value),
      super.paint,
      oldLayer: _layer.layer,
    );
  }
}
