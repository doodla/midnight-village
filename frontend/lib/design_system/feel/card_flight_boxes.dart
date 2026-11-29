part of 'card_flight.dart';

class _Hide extends SingleChildRenderObjectWidget {
  const _Hide({required this.spot, required this.whole, super.child});

  final _Spot? spot;
  final bool whole;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _WholeBox(spot, whole: whole);

  @override
  void updateRenderObject(BuildContext context, _WholeBox renderObject) =>
      renderObject
        ..spot = spot
        ..whole = whole;
}

/// Paints its child unless its spot's card is flying; laid out and hit as
/// always.
class _HideBox extends RenderProxyBox {
  _HideBox(this._spot);

  _Spot? _spot;

  set spot(_Spot? value) {
    if (value == _spot) return;
    if (attached) _leave();
    _spot = value;
    if (attached) _join();
    markNeedsPaint();
  }

  bool get _hidden => _spot?.hidden.value ?? false;

  void _changed() => markNeedsPaint();

  void _join() => _spot?.hidden.addListener(_changed);

  void _leave() => _spot?.hidden.removeListener(_changed);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _join();
  }

  @override
  void detach() {
    _leave();
    super.detach();
  }

  @override
  bool paintsChild(RenderBox child) => !_hidden;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_hidden) super.paint(context, offset);
  }
}

/// All of a take-off's child: hidden once its card flies while [whole] is
/// set, and so until it is taken away.
class _WholeBox extends _HideBox {
  _WholeBox(super.spot, {required bool whole}) : _whole = whole;

  bool _whole;
  var _latched = false;

  set whole(bool value) {
    if (value == _whole) return;
    _whole = value;
    _latch();
    markNeedsPaint();
  }

  void _latch() {
    if (_whole && super._hidden) _latched = true;
  }

  @override
  bool get _hidden => _latched;

  @override
  void _changed() {
    _latch();
    super._changed();
  }

  @override
  void _join() {
    super._join();
    _latch();
  }
}

class _PictureBox extends _HideBox {
  _PictureBox(super.spot);

  Rect get drawnRect =>
      MatrixUtils.transformRect(getTransformTo(null), Offset.zero & size);

  @override
  void _join() {
    super._join();
    _spot?.picture = this;
  }

  @override
  void _leave() {
    if (_spot?.picture == this) _spot?.picture = null;
    super._leave();
  }

  @override
  void performLayout() {
    super.performLayout();
    _spot?.size = size;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _spot?.lastRect = drawnRect;
    super.paint(context, offset);
  }
}

class _Flying extends SingleChildRenderObjectWidget {
  const _Flying({
    required this.flight,
    required this.from,
    required this.to,
    this.pinned = false,
    super.child,
  });

  final Animation<double> flight;
  final Rect from;
  final _Spot to;
  final bool pinned;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _FlightBox(flight, from, to, pinned: pinned);

  @override
  void updateRenderObject(BuildContext context, _FlightBox renderObject) =>
      renderObject
        ..flight = flight
        ..from = from
        ..to = to
        ..pinned = pinned;
}

/// The overlay's whole size; its child, laid out at the landing picture's
/// size, drawn from [from] to the landing picture's rect, scaled and moved
/// together on [Motion.curve] by the flight's time; [pinned], drawn where
/// the landing picture is in every frame of the flight, as faded as it is
/// (the screen it is on fading in).
class _FlightBox extends RenderBox with RenderObjectWithChildMixin<RenderBox> {
  _FlightBox(this._flight, this.from, this.to, {required this.pinned});

  Animation<double> _flight;
  Rect from;
  _Spot to;
  bool pinned;

  set flight(Animation<double> value) {
    if (value == _flight) return;
    if (attached) _flight.removeListener(markNeedsLayout);
    _flight = value;
    if (attached) _flight.addListener(markNeedsLayout);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _flight.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _flight.removeListener(markNeedsLayout);
    super.detach();
  }

  Size get _landing => to.size ?? from.size;

  @override
  void performLayout() {
    size = constraints.biggest;
    child?.layout(BoxConstraints.tight(_landing));
  }

  /// The card's rect now, in this box.
  Rect get _rect {
    final box = to.picture;
    final end = box != null && box.attached && box.hasSize
        ? box.drawnRect
        : from;
    final now = pinned
        ? end
        : Rect.lerp(from, end, Motion.curve.transform(_flight.value))!;
    final back = Matrix4.tryInvert(getTransformTo(null));
    return back == null ? now : MatrixUtils.transformRect(back, now);
  }

  Matrix4 get _matrix {
    final rect = _rect;
    final child = this.child!.size;
    return Matrix4.translationValues(rect.left, rect.top, 0)..scaleByDouble(
      child.width == 0 ? 1 : rect.width / child.width,
      child.height == 0 ? 1 : rect.height / child.height,
      1,
      1,
    );
  }

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      false;

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.multiply(_matrix);

  /// The fades over the landing picture.
  int get _alpha {
    var alpha = 1.0;
    for (var box = to.picture?.parent; box != null; box = box.parent) {
      if (box is RenderAnimatedOpacity) alpha *= box.opacity.value;
      if (box is RenderOpacity) alpha *= box.opacity;
    }
    return Color.getAlphaFromOpacity(alpha);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (pinned) {
      context.pushOpacity(
        offset,
        _alpha,
        (context, offset) => _paintAt(context, offset, child),
      );
      return;
    }
    _paintAt(context, offset, child);
  }

  void _paintAt(PaintingContext context, Offset offset, RenderBox child) {
    context.pushTransform(
      needsCompositing,
      offset,
      _matrix,
      (context, offset) => context.paintChild(child, offset),
    );
  }
}
