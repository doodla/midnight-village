import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Round the title of a screen, and its clock: what is laid over the screen
/// stays under it (this phone's settings, their sheet and the dimming). It
/// draws nothing.
class ScreenHead extends SingleChildRenderObjectWidget {
  const ScreenHead({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderScreenHead(ScreenHeads._of(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderScreenHead).among = ScreenHeads._of(context);
}

/// Round the screens: every [ScreenHead] now on them is in [heads].
class ScreenHeads extends InheritedWidget {
  const ScreenHeads({super.key, required this.heads, required super.child});

  final Set<RenderBox> heads;

  static Set<RenderBox>? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ScreenHeads>()?.heads;

  /// Where the lowest of [heads] ends, from the top of the app; 0 with none.
  static double endOf(Iterable<RenderBox> heads) => heads
      .where((head) => head.hasSize)
      .map((head) => head.localToGlobal(head.size.bottomLeft(Offset.zero)).dy)
      .fold(0, math.max);

  @override
  bool updateShouldNotify(ScreenHeads old) => heads != old.heads;
}

class _RenderScreenHead extends RenderProxyBox {
  _RenderScreenHead(this._among);

  Set<RenderBox>? _among;
  set among(Set<RenderBox>? value) {
    if (identical(value, _among)) return;
    _among?.remove(this);
    _among = value;
    if (attached) _among?.add(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _among?.add(this);
  }

  @override
  void detach() {
    _among?.remove(this);
    super.detach();
  }
}
