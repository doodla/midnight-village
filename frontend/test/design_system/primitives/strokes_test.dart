import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';

import '../../../test_screens/end_board_pages.dart';
import '../../../test_screens/shell_fixtures.dart';
import '../../helpers/drawn_straight.dart';

// On the web a frame that moves anything sends every stroke of its picture
// again, and a torn path is rasterised again each time. The talk and the end
// board at ten players hold the most torn paper: their strokes have a
// ceiling, drawn call by call as a moving piece is, and no paint carries a
// blur of nothing (a filter the phone sets up for no pixel).

void main() {
  for (final (name, pump, paths, strokes) in [
    ('the talk at ten', pumpTalkTenLong, 650, 1060),
    (
      'the end board at ten',
      (WidgetTester t) => pumpEndBoard(t, endTen(), top: true),
      106,
      385,
    ),
  ]) {
    testWidgets('$name draws few strokes', (tester) async {
      tester.view
        ..physicalSize = const Size(412, 915) * 2.625
        ..devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      await pump(tester);
      await tester.pump(const Duration(seconds: 1));

      // The test binding leaves every blur out while this is set.
      debugDisableShadows = false;
      final all = _count(tester.binding.renderViews.first.child!);
      final tags = [
        for (final e in find.byType(NameTag).evaluate())
          _count(e.renderObject!),
      ];
      debugDisableShadows = true;
      printOnFailure('$all; the name tags: ${tags.join('; ')}');
      expect(all.noBlur, 0, reason: 'a blur of nothing is still a filter');
      expect(all.paths, lessThanOrEqualTo(paths));
      expect(all.strokes, lessThanOrEqualTo(strokes));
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
  Iterable<Invocation> get _calls => invocations.map((i) => i.invocation);

  int _of(String kind) =>
      _calls.where((c) => '${c.memberName}'.contains('"$kind')).length;

  int get strokes => _of('draw');
  int get clips => _of('clip');
  int get paths => _calls.where((c) => c.memberName == #drawPath).length;

  int get noBlur => [
    for (final call in _calls)
      for (final paint in call.positionalArguments.whereType<Paint>())
        if (BlurStyle.values.any(
          (style) => paint.maskFilter == MaskFilter.blur(style, 0),
        ))
          paint,
  ].length;

  @override
  String toString() =>
      '$strokes strokes, $paths of them paths; $clips clips, '
      '$noBlur blurs of nothing';
}
