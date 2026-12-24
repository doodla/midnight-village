// The screen over a phone held sideways, at sizes the gallery has none of: one
// PNG a size of the village lying, mid-turn and standing, and with reduced
// motion.
//   flutter test test_screens/upright_pictures_test.dart --dart-define=UPRIGHT_DIR=<folder>
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/app.dart';
import 'package:midnight_village/design_system/layout/space.dart';

const _dir = String.fromEnvironment(
  'UPRIGHT_DIR',
  defaultValue: 'build/upright',
);
const _ratio = 2.0;
const _sizes = [Size(640, 280), Size(750, 331), Size(568, 232)];

Future<void> _picture(WidgetTester tester, Size size, String name) async {
  final png = await tester.runAsync(() async {
    final image = await captureImage(tester.binding.rootElement!);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes!.buffer.asUint8List();
  });
  File('$_dir/${size.width.toInt()}x${size.height.toInt()}-$name.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png!);
}

void main() {
  for (final size in _sizes) {
    for (final still in [false, true]) {
      testWidgets('$size ${still ? 'still' : 'turning'}', (tester) async {
        tester.view.physicalSize = size * _ratio;
        tester.view.devicePixelRatio = _ratio;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(disableAnimations: still);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await tester.pumpWidget(const ProviderScope(child: App()));
        await tester.runAsync(
          () => Future.wait([
            for (final e in find.byType(Image).evaluate())
              precacheImage((e.widget as Image).image, e),
          ]),
        );
        await tester.pump();
        if (still) {
          await _picture(tester, size, 'reduced-motion');
        } else {
          Future<void> on(double share) => tester.pump(Motion.ambient * share);
          await on(0.05);
          await _picture(tester, size, '1-lying');
          await on(0.22);
          await _picture(tester, size, '2-mid-turn');
          await on(0.33);
          await _picture(tester, size, '3-standing');
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 30));
      });
    }
  }
}
