p = "lib/inv_canvas.dart"
s = open(p).read()
s = s.replace(
    "import 'dart:ui';",
    "import 'dart:ui';\nimport 'package:flutter/rendering.dart' show RenderObject;\nimport 'package:flutter/widgets.dart' show Element, DebugCreator;",
    1,
)
a = s.index("  static String _at() {")
b = s.index("  static String _paint(")
s = (
    s[:a]
    + """  static String _at() {
    final by = RenderObject.debugActivePaint;
    return _names[by ?? _names] ??= _named(by);
  }
  static final _names = Expando<String>();
  static const _plain = {
    'DecoratedBox', 'CustomPaint', 'Padding', 'Center', 'Align', 'SizedBox', 'Stack', 'Positioned', 'Column', 'Row', 'Builder', 'LayoutBuilder',
    'Semantics', 'KeyedSubtree', 'ConstrainedBox', 'Container', 'Transform', 'RepaintBoundary', 'AnimatedBuilder', 'IgnorePointer', 'Expanded',
    'Flexible', 'ExcludeSemantics', 'Listener', 'ListenableBuilder', 'FittedBox', 'ClipOval', 'RichText', 'RawImage', 'Opacity', 'FadeTransition', 'AnimatedOpacity',
  };
  static String _named(RenderObject? by) {
    if (by?.debugCreator case DebugCreator(:final element)) {
      final names = <String>[];
      bool add(Element e) {
        final n = '${e.widget.runtimeType}';
        if (!_plain.contains(n) && !n.contains('<')) names.add(n);
        return names.length < 4;
      }
      if (add(element)) element.visitAncestorElements(add);
      return names.join(' < ');
    }
    return '$by';
  }
  static final _points = <String, int>{};
  /// Corners met when walking the outline in half-pixel steps (a curve counts at each step).
  static int pointsOf(Path path) {
    var n = 0;
    for (final m in path.computeMetrics()) {
      final t0 = m.getTangentForOffset(0)?.position ?? Offset.zero;
      n += _points['${m.length.toStringAsFixed(3)} ${t0.dx.toStringAsFixed(1)} ${t0.dy.toStringAsFixed(1)}'] ??= () {
        var c = 1; double? was;
        for (var d = 0.0; d <= m.length; d += 0.5) {
          final a = m.getTangentForOffset(d)!.angle;
          if (was != null && (a - was!).abs() > 1e-3) c++;
          was = a;
        }
        return c;
      }();
    }
    return n;
  }

"""
    + s[b:]
)
s = s.replace("final int masks;", "int points = 0;\n  final int masks;")
s = s.replace(
    "ops.add(InvOp(kind, play, at, clip, _mask, _at(), what));",
    "ops.add(InvOp(kind, play, at, clip, _mask, _at(), what)..points = _next);\n    _next = 0;",
)
s = s.replace("  var _mask = 0;", "  var _mask = 0;\n  var _next = 0;", 1)
s = s.replace(
    "final k = Path.from(path); _draw(",
    "final k = Path.from(path); _next = pointsOf(k); _draw(",
)
s = s.replace("    _do('clipPath',", "    _next = pointsOf(path);\n    _do('clipPath',")
s = s.replace(
    "o.masks + _mask, o.at, '${o.what} kept'));",
    "o.masks + _mask, o.at, '${o.what} kept')..points = o.points);",
)
open(p, "w").write(s)
