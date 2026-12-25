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
      _Listed(ScreenHeads._of(context)?._heads);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _Listed).among = ScreenHeads._of(context)?._heads;
}

/// Round what a screen draws over itself and may draw over its title (a held
/// face on a small phone): a title it reaches is not in sight. It draws
/// nothing.
class OverHeads extends SingleChildRenderObjectWidget {
  const OverHeads({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _Listed(ScreenHeads._of(context)?._over);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _Listed).among = ScreenHeads._of(context)?._over;
}

/// Round the screens: every [ScreenHead] now on them is in [heads].
class ScreenHeads extends InheritedWidget {
  const ScreenHeads({super.key, required this.heads, required super.child});

  final HeadsNow heads;

  static HeadsNow? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ScreenHeads>()?.heads;

  @override
  bool updateShouldNotify(ScreenHeads old) => heads != old.heads;
}

/// The titles and clocks on the screens now, and what lies over them.
class HeadsNow {
  final _heads = <RenderBox>{};
  final _over = <RenderBox>{};

  /// Where the lowest title ends, from the top of the app; 0 with none.
  double get end => _heads
      .where((head) => head.hasSize)
      .map((head) => head.localToGlobal(head.size.bottomLeft(Offset.zero)).dy)
      .fold(0, math.max);

  /// Whether something lies over a title now.
  bool get covered => _over.any(
    (box) => box.hasSize && box.localToGlobal(Offset.zero).dy < end,
  );
}

class _Listed extends RenderProxyBox {
  _Listed(this._among);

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
