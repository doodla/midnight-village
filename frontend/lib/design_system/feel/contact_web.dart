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
  final shade = web.HTMLDivElement()..setAttribute('aria-hidden', 'true');
  shade.style.cssText =
      'position:fixed;pointer-events:none;z-index:1;will-change:opacity;'
      'left:${rect.left}px;top:${rect.top}px;width:${rect.width}px;'
      'height:${rect.height}px;border-radius:${radius}px;'
      'background:rgba(0,0,0,.14);box-shadow:inset 0 2px rgba(0,0,0,.18)';
  web.document.body?.append(shade);
  // A quick lift can precede the first paint. Give even that tap the
  // ordinary press duration. A cancelled gesture clears it immediately.
  final timer = Timer(Motion.press, () => shade.remove());
  return () {
    timer.cancel();
    shade.remove();
  };
}
