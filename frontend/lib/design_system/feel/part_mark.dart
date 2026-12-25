import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'foot_guard.dart';

/// The parts one screen marks (`ChangePart`), told to its `PartedScreen`.
class PartRoll {
  final _marks = <RenderPartMark>{};

  /// Rises when a part comes, goes or takes another name.
  int get changes => _changes;
  var _changes = 0;

  void _add(RenderPartMark mark) {
    if (_marks.add(mark)) _changes++;
  }

  void _remove(RenderPartMark mark) {
    if (_marks.remove(mark)) _changes++;
  }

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
    this.roll,
    this.guard,
    super.child,
  });

  final Object name;
  final PartRoll? roll;

  /// A screen's foot: takes no press while it is asleep.
  final FootGuard? guard;

  @override
  RenderPartMark createRenderObject(BuildContext context) =>
      RenderPartMark(name, roll, guard);

  @override
  void updateRenderObject(BuildContext context, RenderPartMark renderObject) =>
      renderObject
        ..name = name
        ..roll = roll;
}

/// The render side of [PartMark]. While its screen's change moves it, it
/// is apart ([PartRoll.apart]): drawn by the screen, not where it stands.
class RenderPartMark extends RenderProxyBox {
  RenderPartMark(this._name, this._roll, this._guard);

  Object _name;
  Object get name => _name;
  set name(Object name) {
    if (name == _name) return;
    _name = name;
    _roll?._changes++;
  }

  PartRoll? _roll;

  /// Its screen's, for as long as it is in it ([PartMark.guard]).
  final FootGuard? _guard;

  set roll(PartRoll? roll) {
    if (roll == _roll) return;
    if (attached) _roll?._remove(this);
    _roll = roll;
    if (attached) _roll?._add(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _roll?._add(this);
    _guard?.feet++;
  }

  @override
  void detach() {
    _roll?._remove(this);
    _guard?.feet--;
    super.detach();
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!(_guard?.asleep ?? false)) {
      return super.hitTest(result, position: position);
    }
    if (!size.contains(position)) return false;
    result.add(_LetGo(this, position));
    return true;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (entry is _LetGo && event is PointerDownEvent) _guard?.drop(event);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!(_roll?.apart?.call(this) ?? false)) super.paint(context, offset);
  }
}

/// A finger landing on a foot asleep.
class _LetGo extends BoxHitTestEntry {
  _LetGo(super.target, super.localPosition);
}
