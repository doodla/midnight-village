import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Where the one thing [finder] finds is on the glass, read from the layers
/// (the paint, not the layout): a thing drawn on its way to its place is where
/// the eye sees it. In the view's own pixels.
Rect drawnPlace(WidgetTester tester, Finder finder) {
  final box = tester.renderObject<RenderBox>(finder);
  RenderObject own = box;
  while (!own.isRepaintBoundary) {
    own = own.parent!;
  }
  final chain = <Layer>[];
  // ignore: invalid_use_of_protected_member
  for (Layer? at = own.debugLayer; at != null; at = at.parent) {
    chain.add(at);
  }
  final to = Matrix4.identity();
  for (var i = chain.length - 1; i > 0; i--) {
    (chain[i] as ContainerLayer).applyTransform(chain[i - 1], to);
  }
  // A boundary's own layer carries where it stands in the one above it.
  (chain.first as ContainerLayer).applyTransform(
    (chain.first as ContainerLayer).firstChild,
    to,
  );
  return MatrixUtils.transformRect(
    to..multiply(box.getTransformTo(own)),
    Offset.zero & box.size,
  );
}
