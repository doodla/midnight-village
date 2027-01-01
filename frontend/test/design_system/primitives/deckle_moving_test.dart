import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/deckle.dart';

// A deckled edge at rest is cut where it lies and kept, as on main: nothing
// more (no moved copy is made or kept for it), so a screen of paper costs
// what it did. Only a press's blend (`DeckleBorder.whileMoving`) keeps one
// edge per size and moves it, instead of tearing a new one every frame; and
// it starts from the resting edge of that size, so the frame the finger
// lands tears nothing.

void main() {
  test('the fill and the edge bands use one set of torn points', () {
    const edge = DeckleBorder(seed: 4103, grain: true);
    const rect = Rect.fromLTWH(16, 32, 288, 44);
    final canvas = TestRecordingCanvas();
    final before = DeckleBorder.pointSets;
    edge.paintInterior(canvas, rect, Paint());
    edge.paint(canvas, rect);
    expect(DeckleBorder.pointSets - before, 1);
    expect(edge.partPaths(rect), hasLength(9));
  });

  test('a moving paper shadow draws the same four paths at each offset', () {
    const edge = DeckleBorder(seed: 4104);
    const rest = Rect.fromLTWH(16, 32, 288, 44);
    final paint = Paint();
    List<Path> paths(TestRecordingCanvas canvas) => [
      for (final call in canvas.invocations)
        if (call.invocation.memberName == #drawPath)
          call.invocation.positionalArguments.first as Path,
    ];

    final first = TestRecordingCanvas();
    edge.paintInterior(first, rest, paint);
    final atRest = paths(first);
    expect(atRest, hasLength(4));
    DeckleBorder.whileMoving(() {
      for (var i = 1; i <= 6; i++) {
        final shift = Offset(-i * .2, i * .25);
        final canvas = TestRecordingCanvas();
        edge.paintInterior(canvas, rest.shift(shift), paint);
        expect(paths(canvas), atRest);
        final translation = canvas.invocations
            .singleWhere((call) => call.invocation.memberName == #translate)
            .invocation
            .positionalArguments;
        expect(translation[0], closeTo(shift.dx, 1e-6));
        expect(translation[1], closeTo(shift.dy, 1e-6));
        expect(canvas.getSaveCount(), 0);
      }
    });
  });

  test('at rest an edge is cut where it lies and no moved copy is kept', () {
    const edge = DeckleBorder(seed: 4101, depth: 2.4, step: 6);
    final kept = DeckleBorder.movedKept;
    final torn = DeckleBorder.tornCount;
    for (var i = 0; i < 5; i++) {
      edge.getOuterPath(Rect.fromLTWH(10.0 * i, 3, 120 + i.toDouble(), 40));
    }
    expect(DeckleBorder.tornCount, torn + 5);
    expect(DeckleBorder.movedKept, kept, reason: 'a rest edge kept a copy');
  });

  test('while moving, one edge per size is moved, not torn every frame', () {
    const edge = DeckleBorder(seed: 4102, depth: 2.4, step: 6);
    const size = Size(140, 44);
    final rest = edge.getOuterPath(const Offset(20, 30) & size);
    final torn = DeckleBorder.tornCount;
    final moved = <Path>[];
    DeckleBorder.whileMoving(() {
      for (var i = 1; i <= 6; i++) {
        moved.add(edge.getOuterPath(Offset(20, 30 + i * 0.25) & size));
      }
    });
    // The press's frames (the first one too) tear nothing: the resting
    // edge of that size is moved.
    expect(DeckleBorder.tornCount, torn);
    // The moved edge is the resting one, moved.
    final at = moved.last.getBounds();
    final from = rest.getBounds().shift(const Offset(0, 6 * 0.25));
    expect(at.left, closeTo(from.left, 1e-6));
    expect(at.top, closeTo(from.top, 1e-6));
    expect(at.size.width, closeTo(from.size.width, 1e-6));
    expect(at.size.height, closeTo(from.size.height, 1e-6));
  });
}
