import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A place beside the page, for the `view` of a [ViewAnchor], where a widget is
/// laid out and drawn with no frame of the page: a frame draws the whole page
/// again. It has the page's theme, words and sizes; no finger, screen reader,
/// focus or clock of its own reaches it. Empty until [OffPageElement.show].
class OffPage extends RenderObjectWidget {
  const OffPage({super.key, required this.view});

  final ui.FlutterView view;

  @override
  OffPageElement createElement() => OffPageElement(this);

  @override
  RenderView createRenderObject(BuildContext context) => RenderView(view: view);
}

/// Everything here is asked for between two frames, never in one.
class OffPageElement extends RenderTreeRootElement {
  OffPageElement(OffPage super.widget);

  final _pipeline = PipelineOwner();
  Element? _child;
  var _begun = false;

  /// What changes in here waits for the next [show]; no frame builds it.
  @override
  final BuildScope buildScope = BuildScope();

  @override
  RenderView get renderObject => super.renderObject as RenderView;

  /// Builds [child] anew and lays it out at [size] on a glass of [pixelRatio].
  void show(Widget child, {required Size size, required double pixelRatio}) {
    clear();
    renderObject.configuration = ViewConfiguration(
      physicalConstraints: BoxConstraints.tight(size * pixelRatio),
      logicalConstraints: BoxConstraints.tight(size),
      devicePixelRatio: pixelRatio,
    );
    if (!_begun) renderObject.prepareInitialFrame();
    _begun = true;
    _put(
      _Sheet(
        child: TickerMode(enabled: false, child: ExcludeFocus(child: child)),
      ),
    );
    _pipeline
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
  }

  /// Takes down what stands here.
  void clear() {
    if (_child == null) return;
    _put(null);
    owner!.finalizeTree();
  }

  /// A build asked for in here, unlike any other, asks for no frame.
  void _put(Widget? child) =>
      owner!.buildScope(this, () => _child = updateChild(_child, child, null));

  /// A picture of [part] of what stands here, as large as it is on the glass:
  /// an effect is built for its size there.
  ui.Image draw(Rect part) => (_child!.renderObject! as _RenderSheet).draw(
    part,
    renderObject.configuration.devicePixelRatio,
  );

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    _pipeline.rootNode = renderObject;
  }

  @override
  void activate() {
    super.activate();
    _pipeline.rootNode = renderObject;
  }

  @override
  void deactivate() {
    _pipeline.rootNode = null;
    super.deactivate();
  }

  @override
  void unmount() {
    _pipeline.dispose();
    super.unmount();
  }

  @override
  void visitChildren(ElementVisitor visitor) {
    if (_child case final child?) visitor(child);
  }

  @override
  void forgetChild(Element child) {
    _child = null;
    super.forgetChild(child);
  }

  @override
  void insertRenderObjectChild(RenderBox child, Object? slot) =>
      renderObject.child = child;

  @override
  void moveRenderObjectChild(RenderBox child, Object? from, Object? to) {}

  @override
  void removeRenderObjectChild(RenderBox child, Object? slot) =>
      renderObject.child = null;
}

class _Sheet extends SingleChildRenderObjectWidget {
  const _Sheet({required super.child});

  @override
  _RenderSheet createRenderObject(BuildContext context) => _RenderSheet();
}

class _RenderSheet extends RenderRepaintBoundary {
  ui.Image draw(Rect part, double pixelRatio) =>
      (layer! as OffsetLayer).toImageSync(part, pixelRatio: pixelRatio);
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
