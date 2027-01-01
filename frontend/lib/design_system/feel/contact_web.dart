import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../layout/space.dart';

/// Darken the face while the browser is still rasterizing Flutter's first
/// pressed frame. No input, text, vote state or focus lives in this layer.
VoidCallback? contactShade(BuildContext context, double radius) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  final rect = Rect.fromPoints(
    box.localToGlobal(Offset.zero),
    box.localToGlobal(box.size.bottomRight(Offset.zero)),
  ).deflate(3);
  if (rect.isEmpty || !rect.isFinite) return null;
  return _show(
    rect,
    'border-radius:${radius}px;'
    'background:rgba(0,0,0,.14);box-shadow:inset 0 2px rgba(0,0,0,.18)',
  );
}

/// A short ink impression around the touch on cards, rows and other controls.
/// Keep it local to the finger so a tall, partly scrolled card never shades
/// the whole page. A light edge stays visible against night paper.
VoidCallback? contactInk(BuildContext context, Offset position) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || !position.isFinite) return null;
  final bounds = MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
  if (!bounds.isFinite || !bounds.contains(position)) return null;
  const radius = 36.0;
  final rect = bounds.intersect(
    Rect.fromCircle(center: position, radius: radius),
  );
  if (rect.isEmpty) return null;
  final center = position - rect.topLeft;
  return _show(
    rect,
    'border-radius:8px;'
    'background:radial-gradient(circle ${radius}px at ${center.dx}px ${center.dy}px,'
    'rgba(0,0,0,.22) 50%,rgba(255,245,216,.25) 78%,transparent 100%)',
  );
}

VoidCallback _show(Rect rect, String ink) {
  final shade = web.HTMLDivElement()..setAttribute('aria-hidden', 'true');
  shade.style.cssText =
      'position:fixed;pointer-events:none;z-index:1;will-change:opacity;'
      'left:${rect.left}px;top:${rect.top}px;width:${rect.width}px;'
      'height:${rect.height}px;$ink';
  web.document.body?.append(shade);
  // A quick lift can precede the first paint. Give even that tap the
  // ordinary press duration. A cancelled gesture clears it immediately.
  return _expire(shade);
}

VoidCallback _expire(web.HTMLDivElement? shade) {
  void clear() {
    shade?.remove();
    shade = null;
  }

  final timer = Timer(Motion.press, clear);
  return () {
    timer.cancel();
    clear();
  };
}
