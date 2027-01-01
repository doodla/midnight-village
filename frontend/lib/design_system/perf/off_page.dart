import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// [child], laid out where it stands and never drawn on the page: no finger,
/// no screen reader, no focus and no clock of its own reaches it.
/// [RenderOffPage.draw] draws it where nobody sees it.
class OffPage extends StatelessWidget {
  const OffPage({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => _OffPage(
    child: RepaintBoundary(
      child: TickerMode(enabled: false, child: ExcludeFocus(child: child)),
    ),
  );
}

class _OffPage extends SingleChildRenderObjectWidget {
  const _OffPage({required super.child});

  @override
  RenderOffPage createRenderObject(BuildContext context) => RenderOffPage();
}

class RenderOffPage extends RenderProxyBox {
  @override
  void paint(PaintingContext context, Offset offset) {}

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => false;

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {}

  /// A picture of the child as it is laid out now, at the phone's own
  /// [pixelRatio]: an effect is built for the size it has on the glass. Asked
  /// between two frames, never in one.
  ui.Image draw(double pixelRatio) {
    final page = child! as RenderRepaintBoundary;
    page.markNeedsPaint();
    PaintingContext.repaintCompositedChild(page, debugAlsoPaintedParent: true);
    return page.toImageSync(pixelRatio: pixelRatio);
  }
}

/// Has [image] drawn by the page's drawing thread and ends once it is. A
/// picture is drawn only when something reads it, and reading it copies every
/// dot of it on the page's own thread: one dot, drawn from all of it, is read.
Future<void> drawNow(ui.Image image) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(
    image,
    Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
    const Rect.fromLTWH(0, 0, 1, 1),
    ui.Paint(),
  );
  final picture = recorder.endRecording();
  final dot = picture.toImageSync(1, 1);
  picture.dispose();
  try {
    await dot.toByteData();
  } finally {
    dot.dispose();
  }
}
