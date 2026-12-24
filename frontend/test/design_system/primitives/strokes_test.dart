import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_screens/end_board_pages.dart';
import '../../../test_screens/shell_fixtures.dart';
import '../../helpers/drawn_straight.dart';

// The talk and the end board at ten players hold the most torn paper: no
// paint of theirs carries a blur of nothing (a filter the phone sets up for
// no pixel).

void main() {
  for (final (name, pump) in [
    ('the talk at ten', pumpTalkTenLong),
    (
      'the end board at ten',
      (WidgetTester t) => pumpEndBoard(t, endTen(), top: true),
    ),
  ]) {
    testWidgets('$name draws no blur of nothing', (tester) async {
      tester.view
        ..physicalSize = const Size(412, 915) * 2.625
        ..devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      await pump(tester);
      await tester.pump(const Duration(seconds: 1));

      // The test binding leaves every blur out while this is set.
      debugDisableShadows = false;
      final all = _count(tester.binding.renderViews.first.child!);
      debugDisableShadows = true;
      expect(all.noBlur, 0);
    });
  }
}

_Strokes _count(RenderObject root) {
  final canvas = _Strokes();
  drawnStraight(() => _Straight(canvas).paintChild(root, Offset.zero));
  return canvas;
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

/// What a canvas that draws nothing was asked for.
class _Strokes extends TestRecordingCanvas {
  int get noBlur => [
    for (final call in invocations.map((i) => i.invocation))
      for (final paint in call.positionalArguments.whereType<Paint>())
        if (BlurStyle.values.any(
          (style) => paint.maskFilter == MaskFilter.blur(style, 0),
        ))
          paint,
  ].length;
}
