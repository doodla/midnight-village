import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The parts one screen marks (`ChangePart`), told to its `PartedScreen`.
class PartRoll {
  final _marks = <RenderPartMark>{};

  /// The marks laid out on the screen now.
  Iterable<RenderPartMark> get marks => _marks;

  bool holds(RenderPartMark mark) => _marks.contains(mark);

  /// Whether the screen draws [mark] itself now, asked as it paints.
  bool Function(RenderPartMark mark)? apart;
}

/// Where a part of a screen stands, and its kept face ([child], a layer of
/// its own), for `PartedScreen` to move.
class PartMark extends SingleChildRenderObjectWidget {
  const PartMark({
    super.key,
    required this.name,
    this.standing = false,
    this.roll,
    super.child,
  });

  final Object name;

  /// A part only while what holds it stands (`ChangePart.standing`).
  final bool standing;
  final PartRoll? roll;

  @override
  RenderPartMark createRenderObject(BuildContext context) =>
      RenderPartMark(name, roll, standing: standing);

  @override
  void updateRenderObject(BuildContext context, RenderPartMark renderObject) =>
      renderObject
        ..name = name
        ..standing = standing
        ..roll = roll;
}

/// The render side of [PartMark]. While its screen's change moves it, it
/// is apart ([PartRoll.apart]): drawn by the screen, not where it stands.
class RenderPartMark extends RenderProxyBox {
  RenderPartMark(this.name, this._roll, {this.standing = false});

  Object name;
  bool standing;
  PartRoll? _roll;

  set roll(PartRoll? roll) {
    if (roll == _roll) return;
    if (attached) _roll?._marks.remove(this);
    _roll = roll;
    if (attached) _roll?._marks.add(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _roll?._marks.add(this);
  }

  @override
  void detach() {
    _roll?._marks.remove(this);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!(_roll?.apart?.call(this) ?? false)) super.paint(context, offset);
  }
}
