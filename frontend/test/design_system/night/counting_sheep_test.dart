import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/counting_sheep.dart';
import 'package:midnight_village/design_system/primitives/fit_line.dart';
import 'package:midnight_village/design_system/primitives/paper_banner.dart';
import 'package:midnight_village/design_system/primitives/paper_pin.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

import '../../helpers/sheet/sheet_data.dart';
import 'board_harness.dart';

/// Where the sheep is drawn standing at each of its two ends.
List<Rect> _places(WidgetTester tester) {
  final sheep = tester.widget<CountingSheep>(find.byType(CountingSheep));
  final origin = tester.getTopLeft(find.byType(CountingSheep));
  final width = CountingSheep.widthFor(sheep.height);
  return [
    for (final feet in [sheep.ends.$1, sheep.ends.$2])
      Rect.fromLTWH(
        origin.dx + feet.dx - width / 2,
        origin.dy + feet.dy - sheep.height,
        width,
        sheep.height,
      ),
  ];
}

Finder get _banner => find.ancestor(
  of: find.byType(PaperPin),
  matching: find.byType(PaperBanner),
);

void main() {
  for (final size in const [Size(360, 640), Size(411, 915)]) {
    for (final scale in const [1.0, 1.3, 1.6]) {
      testWidgets('the sheep stands in the same place on every phone, whoever '
          'sleeps or chooses, in the sky over the title: '
          '${size.width.toInt()} wide, text x$scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final seen = <Viewer, List<Rect>>{};
        for (final viewer in Viewer.values) {
          await BoardHarness.of(viewer, dress: Dress.paper).pump(tester);
          tester.view.physicalSize = size;
          await tester.pump();
          seen[viewer] = _places(tester);
        }
        expect(seen.values.map((places) => '$places').toSet(), hasLength(1));

        final title = tester.getRect(
          find.descendant(of: _banner, matching: find.byType(FitWords)),
        );
        final pins = [
          for (final pin in find.byType(PaperPin).evaluate())
            tester.getRect(find.byWidget(pin.widget)),
        ];
        for (final place in seen.values.first) {
          expect(place.top, greaterThan(0));
          expect(place.bottom, lessThan(title.top));
          for (final pin in pins) {
            expect(place.overlaps(pin), isFalse, reason: '$place on $pin');
          }
        }
      });
    }
  }

  testWidgets('a screen reader hears nothing of the sheep, and it takes no '
      'touch', (tester) async {
    final semantics = tester.ensureSemantics();
    await BoardHarness.of(Viewer.seer, dress: Dress.paper).pump(tester);
    final drawn = tester.renderObject(
      find.descendant(
        of: find.byType(CountingSheep),
        matching: find.byType(CustomPaint),
      ),
    );
    expect(drawn.debugSemantics, isNull);
    final hit = tester.hitTestOnBinding(_places(tester).first.center);
    expect(hit.path.map((entry) => entry.target), isNot(contains(drawn)));
    semantics.dispose();
  });

  testWidgets('a plain night has no paper to stand on, so no sheep', (
    tester,
  ) async {
    await BoardHarness.of(Viewer.seer).pump(tester);
    expect(find.byType(CountingSheep), findsNothing);
  });
}
