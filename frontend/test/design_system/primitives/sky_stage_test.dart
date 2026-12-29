import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show TransformLayer;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/mood.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = SkyStage.design;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<ByteData> _draw(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: skinTheme(SkinId.fallback.skin),
      home: RepaintBoundary(key: const Key('stage'), child: child),
    ),
  );
  await tester.pump();
  final pixels = await tester.runAsync(() async {
    final image = await captureImage(
      find.byKey(const Key('stage')).evaluate().single,
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes!;
  });
  return pixels!;
}

Future<List<int>> _bytes(WidgetTester tester, Widget child) async =>
    (await _draw(tester, child)).buffer.asUint8List().toList();

/// [child] drawn on the phone: the red, green and blue at a point.
Future<List<int> Function(int x, int y)> _pixels(
  WidgetTester tester,
  Widget child,
) async {
  final pixels = await _draw(tester, child);
  return (int x, int y) {
    final at = 4 * (y * SkyStage.design.width.round() + x);
    return [for (var i = 0; i < 3; i++) pixels.getUint8(at + i)];
  };
}

/// The colour of clear sky at [x] (the stage's left edge), [y] down, at [t].
Future<Color> _skyAt(
  WidgetTester tester,
  double t, {
  int y = 2,
  int x = 2,
  SkyTurn turn = SkyTurn.dawn,
}) async {
  final pixels = await _draw(
    tester,
    SkyStage(clock: AlwaysStoppedAnimation<double>(t), turn: turn),
  );
  final at = 4 * (y * SkyStage.design.width.round() + x);
  return Color.fromARGB(
    pixels.getUint8(at + 3),
    pixels.getUint8(at),
    pixels.getUint8(at + 1),
    pixels.getUint8(at + 2),
  );
}

class _PaintCount extends CustomPainter {
  int frames = 0;

  @override
  void paint(Canvas canvas, Size size) => frames++;

  @override
  bool shouldRepaint(_PaintCount oldDelegate) => false;
}

void main() {
  for (final turn in [SkyTurn.dawn, SkyTurn.afternoon, SkyTurn.dusk]) {
    testWidgets(
      '${turn.name}: only the disc layer moves, without repainting the stage',
      (tester) async {
        _phone(tester);
        final clock = AnimationController(vsync: tester);
        addTearDown(clock.dispose);
        final count = _PaintCount();
        await tester.pumpWidget(
          MaterialApp(
            theme: skinTheme(SkinId.fallback.skin),
            home: RepaintBoundary(
              child: CustomPaint(
                painter: count,
                child: SkyStage(clock: clock, turn: turn),
              ),
            ),
          ),
        );
        await tester.pump();
        // All three scenes start still before the departing screen folds.
        count.frames = 0;
        for (var i = 1; i <= 6; i++) {
          clock.value = i / 100;
          await tester.pump();
        }
        expect(count.frames, 0);
        final before = {
          for (final layer in tester.layers.whereType<TransformLayer>())
            layer: layer.transform?.clone(),
        };
        clock.value = 0.25;
        await tester.pump();
        expect(count.frames, 0);
        final moved = tester.layers.whereType<TransformLayer>().where(
          (layer) =>
              before.containsKey(layer) && layer.transform != before[layer],
        );
        expect(
          moved,
          hasLength(1),
          reason: 'the sun or moon has moved on its original layer',
        );
        if (turn == SkyTurn.afternoon) {
          // Reset the clock while the layer has no listener. The disc stays
          // the sun throughout, so nothing rebuilds it or gives it a tick.
          final sun = moved.single;
          final view = tester.binding.renderViews.single;
          final owner = view.owner!;
          owner.rootNode = null;
          try {
            clock.value = 0;
          } finally {
            owner.rootNode = view;
          }
          await tester.pump();
          expect(tester.layers, contains(sun));
          expect(sun.transform, before[sun]);
        }
      },
    );
  }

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

  testWidgets('the nightfall starts as the table\'s own evening: its first '
      'frame is 02\'s ground, lantern pool and vignette, by pixel, top, '
      'middle and the hill\'s line', (tester) async {
    _phone(tester);
    final table = await _pixels(
      tester,
      const Mood(kind: MoodKind.lantern, light: MoodLight.high, scene: false),
    );
    final stage = await _pixels(
      tester,
      const SkyStage(clock: AlwaysStoppedAnimation(0), turn: SkyTurn.nightfall),
    );
    // The lowest sky there is, just over the hill.
    final line = SkyStage.hillTop.round() - 2;
    for (final (x, y) in [
      (2, 2),
      (195, 2),
      (2, 300),
      (195, 300),
      (195, 380),
      (388, line),
      (195, line - 40),
    ]) {
      final a = table(x, y);
      final b = stage(x, y);
      for (final (i, channel) in ['r', 'g', 'b'].indexed) {
        expect(
          (a[i] - b[i]).abs(),
          lessThanOrEqualTo(2),
          reason: '$channel at ($x, $y): 02 $a, the stage $b',
        );
      }
    }
  });

  testWidgets('at nightfall the warm light ebbs and the sky deepens to night '
      'over at least 150 ms, the top first, the low sky last, and it is night '
      'as the card stands', (tester) async {
    _phone(tester);
    const steps = 44;
    const turn = SkyTurn.nightfall;
    final low = SkyStage.hillTop.round() - 2;
    final topNight = await _skyAt(tester, 1, turn: turn);
    final lowNight = await _skyAt(tester, 1, y: low, x: 195, turn: turn);
    final lowEvening = await _skyAt(tester, 0, y: low, x: 195, turn: turn);
    expect(lowEvening.r, greaterThan(lowNight.r), reason: 'a warm evening');
    double? from;
    double? topDone;
    double? lowDone;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final top = await _skyAt(tester, t, turn: turn);
      if (top != await _skyAt(tester, 0, turn: turn)) from ??= t;
      if (top == topNight) topDone ??= t;
      if (await _skyAt(tester, t, y: low, x: 195, turn: turn) == lowNight) {
        lowDone ??= t;
      }
    }
    final crossing = Motion.nightfall * (lowDone! - from!);
    expect(crossing, greaterThanOrEqualTo(const Duration(milliseconds: 150)));
    expect(topDone, lessThan(lowDone), reason: 'the low sky last');
    final stands =
        Motion.nightStand.inMicroseconds / Motion.nightfall.inMicroseconds;
    expect(lowDone, lessThanOrEqualTo(stands + 1 / steps), reason: 'night');
  });

  testWidgets('at nightfall the stage moves in every frame from the moon\'s '
      'rise to the card standing', (tester) async {
    _phone(tester);
    const frame = 33;
    final total = Motion.nightfall.inMilliseconds;
    final start = (Motion.moonRises.begin * total).round() + frame;
    List<int>? was;
    for (var ms = start; ms <= Motion.nightStand.inMilliseconds; ms += frame) {
      final now = await _bytes(
        tester,
        SkyStage(
          clock: AlwaysStoppedAnimation(ms / total),
          turn: SkyTurn.nightfall,
        ),
      );
      if (was != null) expect(now, isNot(was), reason: 'still at $ms ms');
      was = now;
    }
  });
}
