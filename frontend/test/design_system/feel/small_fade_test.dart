import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/small_fade.dart';

import '../../helpers/frame_pixels.dart';
import '../../helpers/full_surfaces.dart';

/// Two papers over each other with a soft shadow outside their box: what an
/// opacity layer is for, and what a clip too tight would cut.
const _papers = SizedBox(
  width: 60,
  height: 40,
  child: DecoratedBox(
    decoration: BoxDecoration(
      color: Color(0xFFB08850),
      boxShadow: [
        BoxShadow(
          offset: Offset(3, 5),
          blurRadius: 6,
          color: Color(0xA0102040),
        ),
      ],
    ),
    child: Padding(
      padding: EdgeInsets.all(9),
      child: ColoredBox(color: Color(0xFF304878)),
    ),
  ),
);

Future<void> _pump(WidgetTester tester, Widget fade) => tester.pumpWidget(
  Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: const Color(0xFFE8E0D0),
      child: Center(child: Transform.rotate(angle: 0.05, child: fade)),
    ),
  ),
);

void _screen(WidgetTester tester, double ratio) {
  tester.view
    ..physicalSize = const Size(201, 301) * ratio
    ..devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
}

void main() {
  for (final ratio in [1.0, 2.625]) {
    testWidgets('it draws what Opacity draws, to the pixel, at a density of '
        '$ratio', (tester) async {
      _screen(tester, ratio);
      debugDisableShadows = false;
      try {
        for (final opacity in [0.0, 0.1, 0.5, 0.78, 0.99, 1.0]) {
          await _pump(tester, Opacity(opacity: opacity, child: _papers));
          final plain = await FramePixels.of(tester);
          await _pump(tester, SmallFade(opacity: opacity, child: _papers));
          final small = await FramePixels.of(tester);
          expect(small.differFrom(plain), 0, reason: 'at $opacity');
        }
      } finally {
        debugDisableShadows = true;
      }
    });
  }

  testWidgets('it has a layer only between 0 and 1, no larger than the child '
      'and its room', (tester) async {
    _screen(tester, 1);
    for (final opacity in [0.0, 1.0]) {
      await _pump(tester, SmallFade(opacity: opacity, child: _papers));
      expect(tester.layers.whereType<OpacityLayer>(), isEmpty);
      expect(tester.layers.whereType<ClipRectLayer>(), isEmpty);
    }
    await _pump(
      tester,
      const SmallFade(opacity: 0.5, room: 10, child: _papers),
    );
    final fade = fadeSurfaces(tester).single;
    expect(fade.isFull, isFalse);
    expect(fade.cut!.size, const Size(80, 60));

    await _pump(tester, const Opacity(opacity: 0.5, child: _papers));
    expect(fadeSurfaces(tester).single.isFull, isTrue);
  });

  testWidgets('a new opacity does not draw a child again that has a boundary '
      'of its own', (tester) async {
    _screen(tester, 1);
    var drawn = 0;
    final child = RepaintBoundary(
      child: CustomPaint(painter: _Counts(() => drawn++), child: _papers),
    );
    for (final opacity in [0.2, 0.4, 0.6, 1.0, 0.8]) {
      await _pump(tester, SmallFade(opacity: opacity, child: child));
    }
    expect(drawn, 1);
  });

  testWidgets('a screen reader finds it at 0 only where it is asked to', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final named = Semantics(label: 'Ana', child: _papers);
    await _pump(tester, SmallFade(opacity: 0, child: named));
    expect(find.semantics.byLabel('Ana'), findsNothing);
    await _pump(
      tester,
      SmallFade(opacity: 0, alwaysIncludeSemantics: true, child: named),
    );
    expect(find.semantics.byLabel('Ana'), findsOne);
    semantics.dispose();
  });
}

class _Counts extends CustomPainter {
  _Counts(this.onPaint);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(_Counts old) => false;
}
