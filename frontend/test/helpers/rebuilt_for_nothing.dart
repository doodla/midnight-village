import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Counts the widgets built again, and those of them that came out exactly as
/// they were: the same words, picture, paint, size and place in everything
/// under them.
///
/// A rebuild belongs to the widget that asked for it itself (its state, a
/// provider, an inherited value), whoever was handed a new widget by it: that
/// is the one that listens to more than it shows ([askedBy]).
class RebuiltForNothing {
  /// Builds since the last [take]: all, and for nothing.
  var _built = 0;
  var _nothing = 0;

  /// Who asked, and how many parts were built for nothing for it.
  final askedBy = <String, int>{};

  final _last = Expando<Widget>();
  final _before = <Element, List<(RenderObject, List<Object?>)>>{};
  final _rebuilt = <Element>[];
  final _asked = <Element>{};
  var _waits = false;

  void start() => debugOnRebuildDirtyWidget = _onBuild;
  void stop() => debugOnRebuildDirtyWidget = null;

  ({int built, int nothing}) take() {
    final taken = (built: _built, nothing: _nothing);
    _built = _nothing = 0;
    return taken;
  }

  void _onBuild(Element element, bool _) {
    final last = _last[element];
    _last[element] = element.widget;
    if (last == null) return;
    // The same widget again asked by itself; a new one was handed down.
    if (identical(last, element.widget)) _asked.add(element);
    _rebuilt.add(element);
    if (!_before.containsKey(element)) _keep(element, const []);
    if (_waits) return;
    _waits = true;
    SchedulerBinding.instance.addPostFrameCallback((_) => _compare());
  }

  /// What everything under [element] shows, before any of it is built.
  void _keep(Element element, List<List<(RenderObject, List<Object?>)>> above) {
    if (element case RenderObjectElement(:final renderObject)) {
      final shown = (renderObject, _shown(renderObject));
      for (final list in above) {
        list.add(shown);
      }
    }
    final into = element is ComponentElement
        ? [...above, _before[element] = []]
        : above;
    element.visitChildren((child) => _keep(child, into));
  }

  void _compare() {
    for (final element in _rebuilt) {
      if (!element.mounted) continue;
      _built++;
      if (!_same(element)) continue;
      _nothing++;
      var asked = element;
      if (!_asked.contains(element)) {
        element.visitAncestorElements((above) {
          if (!_asked.contains(above)) return true;
          asked = above;
          return false;
        });
      }
      final name = '${asked.widget.runtimeType}';
      askedBy[name] = (askedBy[name] ?? 0) + 1;
    }
    _waits = false;
    _before.clear();
    _rebuilt.clear();
    _asked.clear();
  }

  bool _same(Element element) {
    final before = _before[element]!;
    final now = <RenderObject>[];
    void walk(Element at) {
      if (at is RenderObjectElement) now.add(at.renderObject);
      at.visitChildren(walk);
    }

    walk(element);
    if (now.length != before.length) return false;
    for (final (i, object) in now.indexed) {
      final (was, shown) = before[i];
      if (!identical(object, was) || !_alike(shown, _shown(object))) {
        return false;
      }
    }
    return true;
  }

  static bool _alike(List<Object?> before, List<Object?> now) {
    for (final (i, a) in before.indexed) {
      final b = now[i];
      if (a == b) continue;
      if (a is CustomPainter &&
          b is CustomPainter &&
          a.runtimeType == b.runtimeType &&
          !b.shouldRepaint(a)) {
        continue;
      }
      return false;
    }
    return true;
  }

  /// What [object] draws by itself, and where.
  static List<Object?> _shown(RenderObject object) => [
    if (object.parentData case BoxParentData(:final offset)) offset else null,
    if (object is RenderBox && object.hasSize) object.size else null,
    ...switch (object) {
      RenderParagraph() => [object.text, object.textScaler],
      RenderImage() => [object.image == null, object.opacity?.value],
      RenderCustomPaint() => [object.painter, object.foregroundPainter],
      RenderDecoratedBox() => [object.decoration],
      RenderOpacity() => [object.opacity],
      RenderAnimatedOpacity() => [object.opacity.value],
      RenderPhysicalModel() => [object.color, object.elevation],
      RenderPhysicalShape() => [object.color, object.elevation],
      RenderOffstage() => [object.offstage],
      RenderTransform(:final child?) when object.hasSize => [
        _way(object, child),
      ],
      _ => const <Object?>[],
    },
  ];

  static Matrix4 _way(RenderObject from, RenderObject child) {
    final way = Matrix4.identity();
    from.applyPaintTransform(child, way);
    return way;
  }
}
