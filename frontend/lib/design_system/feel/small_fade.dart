import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../layout/space.dart';

/// A small thing drawn at [opacity], for everything that is not the whole
/// screen. On the web an opacity layer has no size of its own: where nothing
/// cuts it, the browser may make a surface as large as the screen for it. This
/// one cuts it to [child]'s box and [room] round it.
///
/// [room] holds what the child draws outside its box (a shadow, a tilt, a
/// pin): `full_surfaces_test.dart` fails where it is too little. At 1 the
/// child is drawn as if this were not here, and at 0 not at all.
///
/// A new [opacity] draws the child again: one that moves has a
/// [RepaintBoundary] as its child.
class SmallFade extends SingleChildRenderObjectWidget {
  const SmallFade({
    super.key,
    required this.opacity,
    this.room = defaultRoom,
    this.alwaysIncludeSemantics = false,
    super.child,
  });

  /// What the shadows and torn edges of the kit's papers reach.
  static const defaultRoom = Space.xl;

  final double opacity;
  final double room;

  /// Whether a screen reader finds the child at 0 too.
  final bool alwaysIncludeSemantics;

  @override
  RenderSmallFade createRenderObject(BuildContext context) => RenderSmallFade(
    opacity: opacity,
    room: room,
    alwaysIncludeSemantics: alwaysIncludeSemantics,
  );

  @override
  void updateRenderObject(BuildContext context, RenderSmallFade renderObject) =>
      renderObject
        ..opacity = opacity
        ..room = room
        ..alwaysIncludeSemantics = alwaysIncludeSemantics;
}

/// A [RenderOpacity] whose layer is cut to size, and there only between 0 and
/// 1.
class RenderSmallFade extends RenderOpacity {
  RenderSmallFade({
    super.opacity,
    required double room,
    super.alwaysIncludeSemantics,
  }) : _room = room;

  double get room => _room;
  double _room;
  set room(double value) {
    if (value == _room) return;
    _room = value;
    markNeedsPaint();
  }

  int get _alpha => Color.getAlphaFromOpacity(opacity);

  @override
  bool get isRepaintBoundary => false;

  @override
  bool get alwaysNeedsCompositing =>
      child != null && _alpha > 0 && _alpha < 255;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null || _alpha == 0) return;
    context.paintFaded(
      offset,
      (Offset.zero & size).inflate(room),
      _alpha,
      (context, offset) => context.paintChild(child, offset),
    );
  }
}

extension SmallFades on PaintingContext {
  /// What [painter] draws, at [alpha] (of 255), on a surface no larger than
  /// [within] (from [offset]).
  void paintFaded(
    Offset offset,
    Rect within,
    int alpha,
    PaintingContextCallback painter,
  ) {
    if (alpha == 255) return painter(this, offset);
    pushClipRect(
      true,
      offset,
      within,
      (context, offset) => context.pushOpacity(offset, alpha, painter),
      clipBehavior: Clip.hardEdge,
    );
  }
}
