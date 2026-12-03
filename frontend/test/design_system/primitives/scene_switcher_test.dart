import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/scene_arrival.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../../helpers/frame_pixels.dart';
import '../../helpers/finger.dart';

/// A screen with one button where every screen has it; [taps] counts them.
class _Screen extends StatelessWidget {
  const _Screen(this.name, this.taps);

  final String name;
  final Map<String, int> taps;

  @override
  Widget build(BuildContext context) => Material(
    child: Align(
      alignment: Alignment.bottomCenter,
      child: TextButton(
        key: Key('button-$name'),
        onPressed: () => taps.update(name, (n) => n + 1, ifAbsent: () => 1),
        child: Text('Tap $name'),
      ),
    ),
  );
}

const _dusk = PhaseChange('deal', scene: SceneKind.dusk, beats: []);
const _dawn = PhaseChange('dawn', scene: SceneKind.dawn, beats: []);

PhaseChange _between(String from, String to) => switch ((from, to)) {
  ('table', 'night') => _dusk,
  ('night', 'talk') || ('wait', 'talk') => _dawn,
  _ => PhaseChange.crossfade,
};

Widget _app(
  String stage,
  Map<String, int> taps, {
  bool still = false,
  bool held = false,
  Widget Function(String stage)? build,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: skinTheme(SkinId.fallback.skin),
  builder: (context, app) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    child: GroundScope(ground: GroundKind.night, child: app!),
  ),
  home: SceneSwitcher<String>(
    stage: stage,
    held: held,
    changeBetween: _between,
    child: build?.call(stage) ?? _Screen(stage, taps),
  ),
);

/// The paper edge of the moving sheet: there while a scene runs.
Finder get _edge => find.byKey(const ValueKey('scene'));

/// A screen that is one flat colour, to read the frame's pixels.
const _flat = {
  'table': Color(0xFFFF0000),
  'wait': Color(0xFF00FF00),
  'night': Color(0xFF0000FF),
  'talk': Color(0xFFFF0000),
};

Widget _flatScreen(String stage) => ColoredBox(color: _flat[stage]!);

/// What the arriving screen of a scene is told, in the order of its frames.
class _Watcher extends StatelessWidget {
  const _Watcher(this.name, this.seen);

  final String name;
  final List<(String, double?)> seen;

  @override
  Widget build(BuildContext context) {
    final arrival = SceneArrival.maybeOf(context);
    if (arrival == null) {
      seen.add((name, null));
      return const SizedBox.expand();
    }
    return AnimatedBuilder(
      animation: arrival,
      builder: (context, _) {
        seen.add((name, arrival.value));
        return const SizedBox.expand();
      },
    );
  }
}

void main() {
  const scene = Motion.scene;
  const ms = Duration(milliseconds: 1);

  Future<void> change(
    WidgetTester tester,
    String from,
    String to,
    Map<String, int> taps, {
    bool still = false,
  }) async {
    await tester.pumpWidget(_app(from, taps, still: still));
    await tester.pumpWidget(_app(to, taps, still: still));
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(200, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('the dusk and the dawn run and finish', () {
    for (final (from, to) in [('table', 'night'), ('night', 'talk')]) {
      testWidgets('$from to $to takes Motion.scene, then only $to is left', (
        tester,
      ) async {
        await change(tester, from, to, {});
        await tester.pump();
        expect(find.byKey(Key('button-$from')), findsOneWidget);
        expect(find.byKey(Key('button-$to')), findsOneWidget);
        await tester.pump(scene - ms * 2);
        expect(
          find.byKey(Key('button-$from')),
          findsOneWidget,
          reason: 'still going, not a ${Motion.settle.inMilliseconds} ms fade',
        );
        await tester.pump(ms * 3);
        await tester.pump();
        expect(find.byKey(Key('button-$from')), findsNothing);
        expect(find.byKey(Key('button-$to')), findsOneWidget);
        expect(tester.hasRunningAnimations, isFalse);
      });
    }

    testWidgets('the paper edge goes with the scene', (tester) async {
      await change(tester, 'table', 'night', {});
      await tester.pump();
      expect(_edge, findsOneWidget);
      await tester.pump(scene + ms * 3);
      await tester.pump();
      expect(_edge, findsNothing);
    });

    testWidgets('the arriving screen keeps its state from the first frame '
        'to the last', (tester) async {
      final taps = <String, int>{};
      await change(tester, 'night', 'talk', taps);
      await tester.pump();
      final button = find.byKey(const Key('button-talk'));
      final before = tester.state<State>(button);
      await tester.pump(scene + ms * 3);
      await tester.pump();
      expect(tester.state<State>(button), same(before));
    });

    for (final (from, to) in [('table', 'night'), ('night', 'talk')]) {
      testWidgets('$from to $to: no fade is ever laid over a screen', (
        tester,
      ) async {
        await change(tester, from, to, {});
        await tester.pump();
        for (var at = 0; at <= scene.inMilliseconds; at += 25) {
          for (final fade in tester.widgetList<FadeTransition>(
            find.byType(FadeTransition),
          )) {
            final laidOver = find.descendant(
              of: find.byWidget(fade),
              matching: find.byType(TextButton),
            );
            if (laidOver.evaluate().isEmpty) continue;
            expect(fade.opacity.value, 1.0, reason: 'a screen at $at ms');
          }
          await tester.pump(ms * 25);
        }
      });

      testWidgets('$from to $to: no frame shows one screen through the '
          'other', (tester) async {
        phone(tester);
        await tester.pumpWidget(_app(from, {}, build: _flatScreen));
        await tester.pumpWidget(_app(to, {}, build: _flatScreen));
        await tester.pump();
        for (var at = 0; at <= scene.inMilliseconds; at += 20) {
          final frame = await FramePixels.of(tester);
          // The paper edge (tan: the one thing here with any green in it) and
          // the rows its soft ends touch are not a screen seen through
          // another.
          final edgeRows = {
            for (final (_, y, p) in frame.cells)
              if (FramePixels.green(p) > 20) ...[y - 2, y - 1, y, y + 1, y + 2],
          };
          final mixed = [
            for (final (_, y, p) in frame.cells)
              if (!edgeRows.contains(y) &&
                  FramePixels.red(p) > 40 &&
                  FramePixels.blue(p) > 40)
                p,
          ];
          expect(mixed, isEmpty, reason: 'a blend of the two at $at ms');
          expect(frame.unpainted, 0, reason: 'a gap at $at ms');
          await tester.pump(ms * 20);
        }
      });

      testWidgets('$from to $to: the screens move one way only', (
        tester,
      ) async {
        await change(tester, from, to, {});
        await tester.pump();
        final fromTop = <double>[];
        final toTop = <double>[];
        for (var at = 0; at <= scene.inMilliseconds; at += 50) {
          fromTop.add(tester.getTopLeft(find.byKey(Key('button-$from'))).dy);
          toTop.add(tester.getTopLeft(find.byKey(Key('button-$to'))).dy);
          await tester.pump(ms * 50);
        }
        List<double> sorted(List<double> l) => [...l]..sort();
        if (from == 'table') {
          // The dusk: the arriving sheet comes down, onto where it rests; the
          // table under it barely moves.
          expect(toTop, orderedEquals(sorted(toTop)), reason: 'only down');
          expect(toTop.last - toTop.first, greaterThan(300));
          expect(fromTop.last - fromTop.first, lessThan(40));
        } else {
          // The dawn: the night sinks; the day stays where it is.
          expect(fromTop, orderedEquals(sorted(fromTop)), reason: 'only down');
          expect(fromTop.last - fromTop.first, greaterThan(100));
          expect(toTop.toSet(), hasLength(1), reason: 'the day does not move');
        }
        await tester.pump(scene);
      });
    }

    testWidgets('only the arriving screen is told how far the scene has '
        'brought it', (tester) async {
      final seen = <(String, double?)>[];
      Widget watched(String stage) => _Watcher(stage, seen);
      await tester.pumpWidget(_app('table', {}, build: watched));
      await tester.pumpWidget(_app('night', {}, build: watched));
      await tester.pump();
      await tester.pump(ms * 100);
      await tester.pump(ms * 350);
      final arriving = [
        for (final (name, progress) in seen)
          if (name == 'night' && progress != null) progress,
      ];
      expect(arriving, isNotEmpty);
      expect(arriving.first, lessThan(0.1));
      expect(arriving.last, 1.0, reason: 'landed before the scene is over');
      expect(
        arriving,
        orderedEquals([...arriving]..sort()),
        reason: 'only towards landed',
      );
      await tester.pump(scene);
      await tester.pump();
      expect(seen.last, ('night', null), reason: 'told nothing at rest');
      expect(
        seen.where((s) => s.$1 == 'table' && s.$2 != null),
        isEmpty,
        reason: 'the leaving screen is told nothing',
      );
    });
  });

  group('a tap before the arriving screen has landed settles the scene and '
      'presses nothing; the next tap presses at once', () {
    for (final (from, to) in [('table', 'night'), ('night', 'talk')]) {
      for (final at in [0, 17, 60, 250]) {
        testWidgets('$from to $to, $at ms in', (tester) async {
          final taps = <String, int>{};
          await tester.pumpWidget(_app(from, taps));
          final rest = tester.getCenter(find.byKey(Key('button-$from')));
          await tester.pumpWidget(_app(to, taps));
          await tester.pump();
          if (at > 0) await tester.pump(ms * at);
          expect(find.byKey(Key('button-$from')), findsOneWidget);
          await pressAtLikeAFinger(tester, rest);
          expect(taps, isEmpty, reason: 'its control was not in sight');
          expect(find.byKey(Key('button-$from')), findsNothing);
          expect(_edge, findsNothing, reason: 'settled');
          await pressAtLikeAFinger(tester, rest);
          expect(taps, {to: 1}, reason: 'a fresh tap, with no wait');
        });
      }
    }
  });

  group('a tap once the arriving screen has landed presses it', () {
    for (final (from, to) in [('table', 'night'), ('night', 'talk')]) {
      testWidgets('$from to $to', (tester) async {
        final taps = <String, int>{};
        await tester.pumpWidget(_app(from, taps));
        final rest = tester.getCenter(find.byKey(Key('button-$from')));
        await tester.pumpWidget(_app(to, taps));
        await tester.pump();
        await tester.pump(scene * SceneSwitcher.move + ms * 10);
        expect(find.byKey(Key('button-$from')), findsOneWidget);
        await pressAtLikeAFinger(tester, rest);
        expect(taps, {to: 1});
      });
    }
  });

  testWidgets('in the dawn, a control the night has already sunk off takes '
      'the tap before the scene ends; one still under it does not', (
    tester,
  ) async {
    final taps = <String, int>{};
    Widget build(String stage) => Material(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final at in ['top', 'foot'])
            TextButton(
              key: Key('$stage-$at'),
              onPressed: () =>
                  taps.update('$stage-$at', (n) => n + 1, ifAbsent: () => 1),
              child: Text('$stage $at'),
            ),
        ],
      ),
    );
    await tester.pumpWidget(_app('night', taps, build: build));
    final top = tester.getCenter(find.byKey(const Key('night-top')));
    final foot = tester.getCenter(find.byKey(const Key('night-foot')));
    await tester.pumpWidget(_app('talk', taps, build: build));
    await tester.pump();
    await tester.pump(ms * 200);
    expect(_edge, findsOneWidget, reason: 'the dawn is still running');
    await pressAtLikeAFinger(tester, foot);
    expect(taps, isEmpty, reason: 'the foot was under the night');
    await tester.pumpWidget(_app('night', taps, build: build));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_app('talk', taps, build: build));
    await tester.pump();
    await tester.pump(ms * 200);
    expect(_edge, findsOneWidget, reason: 'the dawn is still running');
    await pressAtLikeAFinger(tester, top);
    expect(taps, {'talk-top': 1}, reason: 'the night had uncovered the top');
  });

  group('no one presses a control they have not seen: 17 ms into a change, '
      'or into its run back, a press goes only to the control drawn whole '
      'where the finger lands, and the next press to the screen shown', () {
    const colours = {
      'table': [Color(0xFF800000), Color(0xFF008000)],
      'night': [Color(0xFF000080), Color(0xFF808000)],
      'talk': [Color(0xFF800080), Color(0xFF008080)],
      'vote': [Color(0xFF404040), Color(0xFFC0C0C0)],
    };
    const places = ['top', 'foot'];
    Widget blocks(String stage, Map<String, int> taps) => Material(
      type: MaterialType.transparency,
      child: Column(
        children: [
          for (final (i, at) in places.indexed)
            Expanded(
              child: SizedBox.expand(
                child: TextButton(
                  key: Key('$stage-$at'),
                  style: TextButton.styleFrom(
                    backgroundColor: colours[stage]![i],
                    shape: const RoundedRectangleBorder(),
                  ),
                  onPressed: () => taps.update(
                    '$stage-$at',
                    (n) => n + 1,
                    ifAbsent: () => 1,
                  ),
                  child: const SizedBox.shrink(),
                ),
              ),
            ),
        ],
      ),
    );
    String? drawnAt(int pixel) {
      for (final MapEntry(key: stage, value: inks) in colours.entries) {
        for (final (i, ink) in inks.indexed) {
          if (ink.toARGB32() == pixel) return '$stage-${places[i]}';
        }
      }
      return null;
    }

    for (final (from, to) in [
      ('table', 'night'),
      ('night', 'talk'),
      ('talk', 'vote'),
    ]) {
      for (final back in [false, true]) {
        for (final at in places) {
          testWidgets('$from to $to${back ? ', refused at 150 ms' : ''}, at '
              'the $at', (tester) async {
            phone(tester);
            final taps = <String, int>{};
            Widget app(String stage) =>
                _app(stage, taps, build: (stage) => blocks(stage, taps));
            await tester.pumpWidget(app(from));
            final rest = tester.getCenter(find.byKey(Key('$from-$at')));
            await tester.pumpWidget(app(to));
            await tester.pump();
            if (back) {
              await tester.pump(ms * 150);
              await tester.pumpWidget(app(from));
              await tester.pump();
            }
            await tester.pump(ms * 17);
            expect(tester.hasRunningAnimations, isTrue, reason: 'moving');
            final drawn = drawnAt(
              (await FramePixels.of(tester)).at(rest.dx, rest.dy),
            );
            await pressAtLikeAFinger(tester, rest);
            expect(
              taps.keys,
              drawn == null ? isEmpty : everyElement(drawn),
              reason: 'drawn there: ${drawn ?? 'no control whole'}',
            );
            expect(tester.hasRunningAnimations, isFalse, reason: 'settled');
            taps.clear();
            await pressAtLikeAFinger(tester, rest);
            expect(taps, {'${back ? from : to}-$at': 1});
          });
        }
      }
    }
  });

  group('with reduce motion the change is a cut', () {
    for (final (from, to) in [('table', 'night'), ('night', 'talk')]) {
      testWidgets('$from to $to: the first frame is the new screen alone', (
        tester,
      ) async {
        await change(tester, from, to, {}, still: true);
        expect(find.byKey(Key('button-$from')), findsNothing);
        expect(find.byKey(Key('button-$to')), findsOneWidget);
        expect(_edge, findsNothing);
        expect(tester.hasRunningAnimations, isFalse);
      });
    }
  });

  group('every other change is a crossfade of Motion.settle', () {
    for (final (from, to) in [
      ('night', 'night2'),
      ('talk', 'vote'),
      ('vote', 'count'),
      ('night', 'table'),
      ('talk', 'night'),
    ]) {
      testWidgets('$from to $to', (tester) async {
        final taps = <String, int>{};
        await change(tester, from, to, taps);
        await tester.pump();
        expect(find.byKey(Key('button-$from')), findsOneWidget);
        expect(_edge, findsNothing, reason: 'no paper edge');
        await tester.pump(Motion.settle - ms * 2);
        expect(find.byKey(Key('button-$from')), findsOneWidget);
        await tester.pump(ms * 3);
        await tester.pump();
        expect(find.byKey(Key('button-$from')), findsNothing);
        expect(find.byKey(Key('button-$to')), findsOneWidget);
        // And a tap in it lands on the new screen too.
        await pressLikeAFinger(tester, find.byKey(Key('button-$to')));
        expect(taps[to], 1);
      });
    }

    testWidgets('the new screen fades in over the old, which stays whole', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(_app('talk', {}, build: _flatScreen));
      await tester.pumpWidget(_app('night', {}, build: _flatScreen));
      await tester.pump();
      await tester.pump(Motion.settle ~/ 2);
      final mid = (await FramePixels.of(tester)).at(100, 200);
      // Blue fading in over red, which stays whole under it: the two share
      // the pixel exactly (a fade of both would leave the ground showing).
      expect(FramePixels.blue(mid), inInclusiveRange(1, 254));
      expect(
        FramePixels.red(mid) + FramePixels.blue(mid),
        inInclusiveRange(254, 256),
      );
    });
  });

  testWidgets('held, the scene lands on the arriving screen\'s frame and '
      'its data swaps in in place: one scene, no second fade', (tester) async {
    final taps = <String, int>{};
    Widget night(String stage) => _Screen(stage, taps);
    Widget card(String stage) => _Screen('$stage-card', taps);
    await tester.pumpWidget(_app('table', taps));
    await tester.pumpWidget(_app('night', taps, held: true, build: night));
    await tester.pump();
    await tester.pump(scene + ms * 100);
    expect(
      find.byKey(const Key('button-table')),
      findsNothing,
      reason: 'the scene does not wait for the data: it lands on the frame',
    );
    await tester.pumpWidget(_app('night', taps, build: card));
    await tester.pump();
    expect(find.byKey(const Key('button-night-card')), findsOneWidget);
    expect(_edge, findsNothing, reason: 'swapped in place, no second scene');
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the next change cuts the running one short: it settles at '
      'once and the next one plays from the settled screen', (tester) async {
    await tester.pumpWidget(_app('night', {}));
    await tester.pumpWidget(_app('wait', {}));
    await tester.pump();
    await tester.pump(ms * 100);
    await tester.pumpWidget(_app('talk', {}));
    await tester.pump();
    expect(find.byKey(const Key('button-night')), findsNothing);
    expect(find.byKey(const Key('button-wait')), findsOneWidget);
    expect(_edge, findsOneWidget, reason: 'the dawn, from the wait');
    await tester.pump(scene + ms * 3);
    await tester.pump();
    expect(find.byKey(const Key('button-wait')), findsNothing);
    expect(find.byKey(const Key('button-talk')), findsOneWidget);
  });
}
