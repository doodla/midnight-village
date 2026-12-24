// The screen over a phone held sideways, at sizes the gallery has none of: one
// PNG a size of the village lying, mid-turn and standing, and with reduced
// motion; and, in `film/`, one picture every quarter second of the first turn,
// the rest after it and the next turn.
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
  final at = '${size.width.toInt()}x${size.height.toInt()}';
  File('$_dir/${name.startsWith('film/') ? name : '$at-$name'}.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png!);
}

Future<void> _load(WidgetTester tester) async {
  await tester.runAsync(
    () => Future.wait([
      for (final e in find.byType(Image).evaluate())
        precacheImage((e.widget as Image).image, e),
    ]),
  );
  await tester.pump();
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
        await _load(tester);
        if (still) {
          await _picture(tester, size, 'reduced-motion');
        } else {
          Future<void> on(double share) => tester.pump(Motion.ambient * share);
          await on(0.05);
          await _picture(tester, size, '1-lying');
          await on(0.35);
          await _picture(tester, size, '2-mid-turn');
          await on(0.3);
          await _picture(tester, size, '3-standing');
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 30));
      });
    }
  }
  testWidgets('the film', (tester) async {
    tester.view.physicalSize = _sizes.first;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(child: App()));
    await _load(tester);
    for (var i = 0; i < 80; i++) {
      await _picture(tester, _sizes.first, 'film/${'$i'.padLeft(2, '0')}');
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });
}
