import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = SkyStage.design;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// The colour of clear sky at the stage's left edge, [y] down, at [t].
Future<Color> _skyAt(
  WidgetTester tester,
  double t, {
  int y = 2,
  SkyTurn turn = SkyTurn.dawn,
}) async {
  final clock = AlwaysStoppedAnimation<double>(t);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: skinTheme(SkinId.fallback.skin),
      home: RepaintBoundary(
        key: const Key('stage'),
        child: SkyStage(clock: clock, turn: turn),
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
  final at = 4 * (y * SkyStage.design.width.round() + 2);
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
    _phone(tester);
    const steps = 50;
    final night = await _skyAt(tester, 0);
    final day = await _skyAt(tester, 1);
    expect(night, isNot(day));
    // Low in the sky, above the roofs: where the day comes first.
    final low = (SkyStage.roofLine * 0.6).round();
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

  testWidgets('at nightfall the sky crosses from day to night over at least '
      '150 ms, painted, its top first, once the sun is setting and before '
      'the moon rests', (tester) async {
    _phone(tester);
    const steps = 50;
    const turn = SkyTurn.nightfall;
    final day = await _skyAt(tester, 0, turn: turn);
    final night = await _skyAt(tester, 1, turn: turn);
    expect(day, isNot(night));
    expect(day, await _skyAt(tester, 1));
    expect(night, await _skyAt(tester, 0));
    final low = (SkyStage.roofLine * 0.6).round();
    final lowNight = await _skyAt(tester, 1, y: low, turn: turn);
    double? from;
    double? lowFrom;
    double? to;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      if (await _skyAt(tester, t, turn: turn) != day) from ??= t;
      final lowSky = await _skyAt(tester, t, y: low, turn: turn);
      if (lowSky != await _skyAt(tester, 0, y: low, turn: turn)) lowFrom ??= t;
      if (lowSky == lowNight) to ??= t;
    }
    final crossing = Motion.nightfall * (to! - from!);
    expect(crossing, greaterThanOrEqualTo(const Duration(milliseconds: 150)));
    expect(from, lessThan(lowFrom!), reason: 'the top turns first');
    expect(from, greaterThan(Motion.sunSets.begin), reason: 'a setting sun');
    expect(to, lessThan(Motion.moonRises.end), reason: 'night as it rests');
  });
}
