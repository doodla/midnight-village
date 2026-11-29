import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

import '../test/helpers/pump_skinned.dart';

const _out = String.fromEnvironment('LEVELS_OUT', defaultValue: 'build/levels');
const _width = 412.0;
const _ratio = 3.0;

const _levels = {
  'full': (3600, 1.0),
  'three-quarters': (225, 0.75),
  'half': (150, 0.5),
  'quarter': (75, 0.25),
  'last-seconds': (4, 0.02),
};

Future<void> _loadImages(WidgetTester tester) async {
  final images = [
    for (final element in find.byType(Image).evaluate())
      ((element.widget as Image).image, element),
  ];
  if (images.isEmpty) return;
  await tester.runAsync(
    () => Future.wait([
      for (final (provider, context) in images)
        precacheImage(provider, context),
    ]),
  );
  await tester.pump();
}

void main() {
  for (final MapEntry(key: name, value: (seconds, share)) in _levels.entries) {
    testWidgets('level $name', (tester) async {
      tester.view.physicalSize = const Size(_width * _ratio, 160 * _ratio);
      tester.view.devicePixelRatio = _ratio;
      addTearDown(tester.view.reset);
      debugDisableShadows = false;
      WidgetsApp.debugAllowBannerOverride = false;
      addTearDown(() => WidgetsApp.debugAllowBannerOverride = true);
      await pumpSkinned(
        tester,
        DressScope(
          dress: Dress.paper,
          child: Align(
            alignment: Alignment.topCenter,
            child: ClockBanner(
              title: 'The village wakes',
              countdown: Countdown.held(seconds, share: share),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      await _loadImages(tester);
      await tester.pump(const Duration(seconds: 2));
      final banner = tester.getRect(find.byType(ClockBanner));
      final png = await tester.runAsync(() async {
        final image = await captureImage(tester.binding.rootElement!);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        return bytes!.buffer.asUint8List();
      });
      File('$_out/$name.png')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(png!);
      File('$_out/$name.rect').writeAsStringSync(
        '${banner.left} ${banner.top} ${banner.right} ${banner.bottom}',
      );
      debugDisableShadows = true;
    });
  }
}
