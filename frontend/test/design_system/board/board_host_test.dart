import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/board_light.dart';
import 'package:midnight_village/design_system/board/board_host.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_places.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';

import '../../helpers/pump_skinned.dart';
import 'bold_harness.dart' show HeardBundle, screenshot;

/// The one board under every stage ([BoardHost]), with stages of a word each.
class _Evening {
  _Evening({this.still = false});

  final bool still;
  final asked = HeardBundle();

  /// What each stage was told, in order.
  final told = <String>[];

  Future<void> show(
    WidgetTester tester,
    String? stage, {
    BoardHour? hour,
    bool lampOut = false,
    List<ArtImage> pictures = const [],
  }) => pumpSkinned(
    tester,
    DefaultAssetBundle(
      bundle: asked,
      child: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: BoardHost(
            child: SceneSwitcher<String>(
              stage: stage ?? 'none',
              changeBetween: (_, _) => PhaseChange.crossfade,
              child: stage == null
                  ? const Text('none')
                  : BoardStage(
                      hour: hour,
                      lampOut: lampOut,
                      pictures: pictures,
                      onStill: (hour) => told.add('$stage ${hour.name}'),
                      child: Text(stage),
                    ),
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> rest(WidgetTester tester) async {
    for (var round = 0; round < 3; round++) {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
      }
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }
}

final Finder _ground = find.byType(BoardGround, skipOffstage: false);

void _phone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('one stage after another lies on the same ground: nothing is '
      'read twice, and the hour changes once', (tester) async {
    _phone(tester, const Size(411, 915));
    const token = ArtImage(
      'assets/skins/shadow_paper/board/moon_80x100.webp',
      pixels: Size(605, 717),
    );
    final evening = _Evening();
    await evening.show(tester, 'first', hour: BoardHour.dusk);
    await evening.rest(tester);
    expect(evening.told, ['first dusk']);
    final state = tester.state(_ground);
    ui.Image? plate() =>
        tester.widget<BoardLight>(find.byType(BoardLight)).now.plate;
    final dusk = plate();

    await evening.show(tester, 'second', pictures: const [token]);
    expect(find.text('first'), findsOneWidget, reason: 'both, for a moment');
    await evening.rest(tester);
    expect(find.text('first'), findsNothing);
    expect(evening.told, ['first dusk', 'second dusk']);
    expect(tester.state(_ground), same(state));
    expect(plate(), same(dusk), reason: 'the hour is as it was');

    await evening.show(tester, 'third', hour: BoardHour.night);
    await evening.rest(tester);
    expect(evening.told, ['first dusk', 'second dusk', 'third night']);
    expect(tester.state(_ground), same(state));
    final read = evening.asked.paths.where((path) => path.contains('/board/'));
    expect(read, hasLength(greaterThan(10)));
    expect(read.toSet(), hasLength(read.length), reason: 'each once: $read');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a screen with a ground of its own has no board under it, and '
      'the board is there when the next stage comes', (tester) async {
    _phone(tester, const Size(360, 640));
    final evening = _Evening();
    await evening.show(tester, null);
    await evening.rest(tester);
    expect(_ground, findsNothing);
    expect(evening.asked.paths, isNot(contains(contains('/board/'))));

    await evening.show(tester, 'first', hour: BoardHour.night);
    await evening.rest(tester);
    final state = tester.state(_ground);
    await evening.show(tester, null);
    await evening.rest(tester);
    expect(find.byType(BoardGround), findsNothing);
    final read = evening.asked.paths.length;

    await evening.show(tester, 'second');
    await tester.pump();
    expect(find.byType(BoardGround), findsOneWidget, reason: 'at once');
    expect(tester.state(_ground), same(state));
    await evening.rest(tester);
    expect(evening.told.last, 'second night');
    expect(evening.asked.paths, hasLength(read));
  });

  for (final size in const [Size(411, 915), Size(360, 640)]) {
    testWidgets('a stage puts the lamp out, on ${size.width.round()} by '
        '${size.height.round()}: dark where the board says it hangs, no warm '
        'light, and nothing else', (tester) async {
      _phone(tester, size);
      final evening = _Evening(still: true);
      Future<List<int>> seen({required bool out}) async {
        await evening.show(tester, 'stage', hour: BoardHour.dusk, lampOut: out);
        await evening.rest(tester);
        final image = await screenshot(tester);
        final bytes = await tester.runAsync(image.toByteData);
        image.dispose();
        return bytes!.buffer.asUint8List();
      }

      final lit = await seen(out: false);
      final out = await seen(out: true);
      final again = await seen(out: false);
      expect(again, lit, reason: 'lit as before');

      final lamp = BoardShape.lampOn(size);
      final glow = BoardShape.glowOn(size);
      final near = Rect.fromCircle(center: glow.center, radius: 60);
      var (darker, inLamp, dimmer, round) = (0, 0, 0, 0);
      for (var y = 0; y < size.height; y++) {
        for (var x = 0; x < size.width; x++) {
          final at = (y * size.width.round() + x) * 4;
          final less = lit[at] - out[at];
          final here = Offset(x + 0.5, y + 0.5);
          if (lamp.deflate(6).contains(here)) {
            inLamp++;
            if (less > 20) darker++;
          } else if (near.contains(here) && !lamp.inflate(1).contains(here)) {
            round++;
            if (less > 0) dimmer++;
          }
          if (less.abs() > 2) {
            expect(
              lamp.inflate(1).contains(here) || glow.contains(here),
              isTrue,
              reason: 'another light at $here',
            );
          }
        }
      }
      expect(darker / inLamp, greaterThan(0.5), reason: 'the lamp is out');
      expect(dimmer / round, greaterThan(0.8), reason: 'no light round it');
    });
  }
}
