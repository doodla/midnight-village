import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/dawn_sky.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

/// The colour of clear sky at the stage's left edge, [y] down, at [t].
Future<Color> _skyAt(WidgetTester tester, double t, {int y = 2}) async {
  final clock = AlwaysStoppedAnimation<double>(t);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: skinTheme(SkinId.fallback.skin),
      home: RepaintBoundary(
        key: const Key('stage'),
        child: DawnSky(clock: clock),
      ),
    ),
  );
  final pixels = await tester.runAsync(() async {
    final image = await captureImage(
      find.byKey(const Key('stage')).evaluate().single,
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes!;
  });
  final at = 4 * (y * DawnSky.design.width.round() + 2);
  return Color.fromARGB(
    pixels!.getUint8(at + 3),
    pixels.getUint8(at),
    pixels.getUint8(at + 1),
    pixels.getUint8(at + 2),
  );
}

void main() {
  testWidgets('the sky crosses from night to day over at least 150 ms, '
      'painted, once the moon is setting and before the sun is out', (
    tester,
  ) async {
    tester.view.physicalSize = DawnSky.design;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const steps = 50;
    final night = await _skyAt(tester, 0);
    final day = await _skyAt(tester, 1);
    expect(night, isNot(day));
    // Low in the sky, above the roofs: where the day comes first.
    final low = (DawnSky.roofLine * 0.6).round();
    final lowNight = await _skyAt(tester, 0, y: low);
    double? from;
    double? to;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      if (await _skyAt(tester, t, y: low) != lowNight) from ??= t;
      if (await _skyAt(tester, t) == day) to ??= t;
    }
    final crossing = Motion.dawn * (to! - from!);
    expect(crossing, greaterThanOrEqualTo(const Duration(milliseconds: 150)));
    expect(from, greaterThan(Motion.moonSets.begin), reason: 'a clear night');
    expect(to, lessThan(Motion.sunRises.end), reason: 'day as the sun rests');
  });
}
