import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/board_light.dart';
import 'package:midnight_village/design_system/board/board_host.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_pictures.dart';
import 'package:midnight_village/design_system/primitives/asked_again.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';

import '../../helpers/pump_skinned.dart';
import 'bold_harness.dart' show HeardBundle;

/// The one board under every stage ([BoardHost]), with stages of a word each.
class _Evening {
  _Evening({String? lost}) : asked = HeardBundle(lost: lost, losses: 50);

  final HeardBundle asked;

  /// What each stage was told, in order.
  final told = <String>[];

  Future<void> show(
    WidgetTester tester,
    String? stage, {
    BoardHour? hour,
    List<ArtImage> pictures = const [],
  }) => pumpSkinned(
    tester,
    DefaultAssetBundle(
      bundle: asked,
      child: BoardHost(
        child: SceneSwitcher<String>(
          stage: stage ?? 'none',
          changeBetween: (_, _) => PhaseChange.crossfade,
          child: stage == null
              ? const Text('none')
              : BoardStage(
                  hour: hour,
                  pictures: pictures,
                  onStill: (hour) => told.add('$stage ${hour.name}'),
                  child: Text(stage),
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
  for (final (next, stock) in [('other', false), (null, false), (null, true)]) {
    final description = stock
        ? 'stock retries stop offstage and resume on the next stage'
        : 'no retry for an old stage picture after leaving for $next';
    testWidgets(description, (tester) async {
      _phone(tester, const Size(360, 640));
      final lost = stock
          ? BoardPictures.front(skinsUnderTest.values.first.art)
          : const ArtImage('private-role.webp', pixels: Size(576, 768));
      final pictures = [if (!stock) lost];
      final strict = AskedAgain.debugOnError;
      AskedAgain.debugOnError = (path, error) {
        if (path != lost.path) strict?.call(path, error);
      };
      addTearDown(() => AskedAgain.debugOnError = strict);
      final evening = _Evening(lost: lost.path);
      await evening.show(tester, 'card', pictures: pictures);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(evening.asked.askedAgain, 1);

      await evening.show(tester, next);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(evening.asked.askedAgain, 1);

      await evening.show(tester, 'new card', pictures: pictures);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(evening.asked.askedAgain, 2);
      await tester.pump(const Duration(seconds: 2));
      expect(evening.asked.askedAgain, 3);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });
  }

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

  testWidgets('the screens keep what they are in the middle of as the board '
      'is laid under them and its lamp comes and goes', (tester) async {
    _phone(tester, const Size(411, 915));
    final page = ValueNotifier(false);
    addTearDown(page.dispose);
    var begun = 0;
    await pumpSkinned(
      tester,
      BoardHost(
        child: _Begins(
          () => begun++,
          child: ValueListenableBuilder(
            valueListenable: page,
            builder: (_, on, _) => on
                ? const BoardStage(child: Text('board'))
                : const Text('none'),
          ),
        ),
      ),
    );
    for (final on in [true, false, true]) {
      page.value = on;
      await tester.pump();
      await tester.pump();
      await tester.pump();
    }
    expect(find.text('board'), findsOneWidget);
    expect(begun, 1);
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
    // The morning made room for the next game's dusk while no stage was there.
    expect(
      [for (final path in evening.asked.paths.skip(read)) path.split('/').last],
      ['day_360x640.webp', 'roofs_day_360x640.webp', 'lamp_day.webp'],
    );
  });
}

class _Begins extends StatefulWidget {
  const _Begins(this.onBegin, {required this.child});

  final VoidCallback onBegin;
  final Widget child;

  @override
  State<_Begins> createState() => _BeginsState();
}

class _BeginsState extends State<_Begins> {
  @override
  void initState() {
    super.initState();
    widget.onBegin();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
