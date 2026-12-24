import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/torn_paper.dart';

/// Lets the torn paper on screen become images, as standing still does: none
/// waits, and none has begun to in the frames it takes to look at each one.
Future<void> untilReady(WidgetTester tester) async {
  var calm = 0;
  for (var frame = 0; frame < 240; frame++) {
    calm = ReadyPapers.waiting == 0 ? calm + 1 : 0;
    if (calm > 3 + ReadyPapers.images.length ~/ 2) return;
    await tester.pump(const Duration(milliseconds: 16));
  }
  fail('${ReadyPapers.waiting} papers still wait for their image');
}

/// What one frame asks of the engine for everything under [root]: each call
/// counted, its layers' parts too. A kept drawing (`drawPicture`) is one of
/// [PaperCalls.pictures]: unopened, its strokes are not in the count.
PaperCalls callsOf(RenderObject root) {
  final canvas = PaperCalls();
  _Straight(canvas).paintChild(root, Offset.zero);
  return canvas;
}

class PaperCalls extends TestRecordingCanvas {
  int _of(bool Function(String name) of) => invocations
      .where((i) => of('${i.invocation.memberName}'.split('"')[1]))
      .length;

  int get strokes =>
      _of((n) => n.startsWith('draw') && n != 'drawPicture') - images;
  int get images => _of((n) => n.startsWith('drawImage'));
  int get pictures => _of((n) => n == 'drawPicture');
  int get clips => _of((n) => n.startsWith('clip'));

  @override
  String toString() =>
      '$strokes strokes, $clips clips, $images images, '
      '$pictures kept drawings';
}

/// Paints the tree on one canvas, its layers' parts too.
class _Straight extends TestRecordingPaintingContext {
  _Straight(super.canvas);

  @override
  void addLayer(Layer layer) {}

  @override
  OpacityLayer pushOpacity(
    Offset offset,
    int alpha,
    PaintingContextCallback painter, {
    OpacityLayer? oldLayer,
  }) {
    if (alpha > 0) painter(this, offset);
    return oldLayer ?? OpacityLayer(alpha: alpha);
  }

  @override
  ColorFilterLayer pushColorFilter(
    Offset offset,
    ColorFilter colorFilter,
    PaintingContextCallback painter, {
    ColorFilterLayer? oldLayer,
  }) {
    painter(this, offset);
    return oldLayer ?? ColorFilterLayer(colorFilter: colorFilter);
  }
}
