import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A repaint boundary only while [press] is away from rest: the frames of a
/// press repaint this part alone, and at rest it draws as if it were not
/// there (a layer of its own would move the antialiasing of its edges).
class PressLayer extends SingleChildRenderObjectWidget {
  const PressLayer({super.key, required this.press, super.child});

  final Animation<double> press;

  @override
  RenderPressLayer createRenderObject(BuildContext context) =>
      RenderPressLayer(press);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderPressLayer renderObject,
  ) => renderObject.press = press;
}

/// [PressLayer]'s render object.
class RenderPressLayer extends RenderProxyBox {
  RenderPressLayer(this._press);

  Animation<double> _press;
  set press(Animation<double> value) {
    if (value == _press) return;
    if (attached) _press.removeListener(_moved);
    _press = value;
    if (attached) _press.addListener(_moved);
    _moved();
  }

  var _layered = false;

  void _moved() {
    final layered = _press.value != 0;
    if (layered == _layered) return;
    _layered = layered;
    // Its layer comes or goes: the parent draws it again, once.
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get isRepaintBoundary => _layered;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _press.addListener(_moved);
    _moved();
  }

  @override
  void detach() {
    _press.removeListener(_moved);
    super.detach();
  }
}
