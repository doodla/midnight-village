import 'package:clock/clock.dart' show Clock, withClock;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/leaving.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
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

/// The nightfall's kind, as `TableChanges.nightfall`: the dawn's beats
/// over its own length.
const _nightfall = PhaseChange(
  'nightfall',
  lasts: Motion.nightfall,
  beats: _beats,
);

/// The dawn's kind: parts on their own beats, as `TableChanges.dawn`.
const _dawn = PhaseChange('dawn', lasts: Motion.dawn, beats: _beats);

const _beats = [
  Beat.leave(length: Motion.groundFade, parts: [ScreenPart.ground]),
  Beat.land(
    at: Motion.groundIn,
    length: Motion.groundArrives,
    parts: [ScreenPart.ground],
  ),
  Beat.leave(
    length: Motion.fold,
    parts: ['foot'],
    move: PartMove.fold,
    curve: Motion.fall,
    reshape: true,
  ),
  Beat.leave(
    length: Motion.fold,
    parts: [Marked()],
    stagger: Motion.foldStagger,
    move: PartMove.fold,
    curve: Motion.fall,
  ),
  Beat.land(
    length: Motion.reshape,
    parts: ['foot'],
    curve: Motion.turnOfSky,
    reshape: true,
  ),
  Beat.land(
    at: Motion.dawnStand,
    length: Motion.boardStand,
    parts: ['board'],
    move: PartMove.fold,
    curve: Motion.climb,
  ),
  Beat.land(
    at: Motion.dawnCards,
    length: Motion.cardStand,
    parts: [Marked(upward: true, within: Motion.standWithin)],
    move: PartMove.fold,
    curve: Motion.stand,
  ),
];

const _landsLate = PhaseChange(
  'late',
  beats: [
    Beat.leave(length: Duration(milliseconds: 100)),
    Beat.land(
      at: Duration(milliseconds: 200),
      length: Duration(milliseconds: 100),
    ),
  ],
);

PhaseChange _between(String from, String to) => switch ((from, to)) {
  ('table', 'night') || ('wait', 'night') => _nightfall,
  ('night', 'talk') => _dawn,
  (_, 'late') => _landsLate,
  _ => PhaseChange.crossfade,
};

Widget _app(
  String stage,
  Map<String, int> taps, {
  bool still = false,
  bool held = false,
  Duration late = Duration.zero,
  Widget Function(String stage)? build,
  PhaseChange? Function(PhaseChange? played, String to)? landed,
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
    late: late,
    landed: landed,
    changeBetween: _between,
    child: build?.call(stage) ?? _Screen(stage, taps),
  ),
);

/// A screen that is one flat colour, to read the frame's pixels.
const _flat = {
  'table': Color(0xFFFF0000),
  'wait': Color(0xFF00FF00),
  'night': Color(0xFF0000FF),
  'talk': Color(0xFFFF0000),
};

Widget _flatScreen(String stage) => ColoredBox(color: _flat[stage]!);

void main() {
  const scene = Motion.nightfall;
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

  group('the nightfall runs and finishes', () {
    for (final (from, to) in [('table', 'night')]) {
      testWidgets('$from to $to takes Motion.nightfall, then only $to is '
          'left', (tester) async {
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

    testWidgets('the arriving screen keeps its state from the first frame '
        'to the last', (tester) async {
      final taps = <String, int>{};
      await change(tester, 'table', 'night', taps);
      await tester.pump();
      final button = find.byKey(const Key('button-night'));
      final before = tester.state<State>(button);
      await tester.pump(scene + ms * 3);
      await tester.pump();
      expect(tester.state<State>(button), same(before));
    });
  });

  group('a tap before the arriving screen has landed settles the scene and '
      'is the press of what it lands on', () {
    for (final (from, to) in [('table', 'night')]) {
      for (final at in [0, 17, 60, 250, 1000, 1800]) {
        testWidgets('$from to $to, $at ms in', (tester) async {
          final taps = <String, int>{};
          await tester.pumpWidget(_app(from, taps));
          final rest = tester.getCenter(find.byKey(Key('button-$from')));
          await tester.pumpWidget(_app(to, taps));
          await tester.pump();
          if (at > 0) await tester.pump(ms * at);
          expect(find.byKey(Key('button-$from')), findsOneWidget);
          await pressAtLikeAFinger(tester, rest);
          expect(taps, {to: 1}, reason: 'no tap is lost');
          expect(find.byKey(Key('button-$from')), findsNothing);
        });
      }
    }
  });

  group('a tap once the arriving screen has landed presses it', () {
    for (final (from, to) in [('table', 'night')]) {
      testWidgets('$from to $to', (tester) async {
        final taps = <String, int>{};
        await tester.pumpWidget(_app(from, taps));
        final rest = tester.getCenter(find.byKey(Key('button-$from')));
        await tester.pumpWidget(_app(to, taps));
        await tester.pump();
        await tester.pump(scene + ms * 10);
        await tester.pump();
        expect(find.byKey(Key('button-$from')), findsNothing);
        await pressAtLikeAFinger(tester, rest);
        expect(taps, {to: 1});
      });
    }
  });

  group('no tap is lost: 17 ms into a change, or into its run back, a '
      'press settles it and goes to the screen shown where the finger '
      'lands', () {
    const places = ['top', 'foot'];
    Widget blocks(String stage, Map<String, int> taps) => Material(
      type: MaterialType.transparency,
      child: Column(
        children: [
          for (final at in places)
            Expanded(
              child: ChangePart(
                name: at,
                child: SizedBox.expand(
                  child: TextButton(
                    key: Key('$stage-$at'),
                    onPressed: () => taps.update(
                      '$stage-$at',
                      (n) => n + 1,
                      ifAbsent: () => 1,
                    ),
                    child: const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    Future<void> pressed(
      WidgetTester tester, {
      required String from,
      required String to,
      required String at,
      required Duration after,
      bool back = false,
    }) async {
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
      await tester.pump(after);
      expect(tester.hasRunningAnimations, isTrue, reason: 'moving');
      await pressAtLikeAFinger(tester, rest);
      expect(taps, {'${back ? from : to}-$at': 1});
      expect(find.byKey(Key('${back ? to : from}-$at')), findsNothing);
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
            await pressed(
              tester,
              from: from,
              to: to,
              at: at,
              after: ms * 17,
              back: back,
            );
          });
        }
      }
    }

    for (final at in places) {
      for (final after in [17, 150, 310, 600, 860]) {
        testWidgets('the dawn, at the $at, $after ms in', (tester) async {
          await pressed(
            tester,
            from: 'night',
            to: 'talk',
            at: at,
            after: ms * after,
          );
        });
      }
    }
  });

  group('with reduce motion the change is a cut', () {
    for (final (from, to) in [('table', 'night')]) {
      testWidgets('$from to $to: the first frame is the new screen alone', (
        tester,
      ) async {
        await change(tester, from, to, {}, still: true);
        expect(find.byKey(Key('button-$from')), findsNothing);
        expect(find.byKey(Key('button-$to')), findsOneWidget);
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
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('held, its data landing mid-change goes on with the change '
      'declared for where it lands, its sky with it', (tester) async {
    Widget sky(String name) => SizedBox.expand(key: Key('sky-$name'));
    final wait = PhaseChange(
      'nightfall',
      lasts: scene,
      beats: _beats,
      sky: (_, _) => sky('wait'),
    );
    final board = PhaseChange(
      'nightfall',
      lasts: scene,
      beats: _beats,
      sky: (_, _) => sky('board'),
    );
    PhaseChange? landed(PhaseChange? played, String to) =>
        to == 'board' ? board : played;
    PhaseChange between(String from, String to) => wait;
    Widget app(String stage, {bool held = false}) => MaterialApp(
      home: SceneSwitcher<String>(
        stage: stage,
        held: held,
        landed: landed,
        changeBetween: between,
        child: _Screen(stage, {}),
      ),
    );
    await tester.pumpWidget(app('table'));
    await tester.pumpWidget(app('night', held: true));
    await tester.pump(ms * 600);
    expect(find.byKey(const Key('sky-wait')), findsOneWidget);
    await tester.pumpWidget(app('board'));
    await tester.pump();
    expect(find.byKey(const Key('sky-board')), findsOneWidget);
    expect(find.byKey(const Key('button-board')), findsOneWidget);
    expect(tester.hasRunningAnimations, isTrue, reason: 'one change, going on');
  });

  testWidgets('the next change cuts the running one short: it settles at '
      'once and the next one plays from the settled screen', (tester) async {
    await tester.pumpWidget(_app('table', {}));
    await tester.pumpWidget(_app('wait', {}));
    await tester.pump();
    await tester.pump(ms * 100);
    await tester.pumpWidget(_app('night', {}));
    await tester.pump();
    expect(find.byKey(const Key('button-table')), findsNothing);
    expect(find.byKey(const Key('button-wait')), findsOneWidget);
    expect(tester.hasRunningAnimations, isTrue, reason: 'the nightfall');
    await tester.pump(scene + ms * 3);
    await tester.pump();
    expect(find.byKey(const Key('button-wait')), findsNothing);
    expect(find.byKey(const Key('button-night')), findsOneWidget);
  });

  testWidgets('the screen that goes is told so; the one shown is not, nor the '
      'one come back to', (tester) async {
    Widget build(String stage) => SizedBox.expand(key: Key('screen-$stage'));
    bool going(String stage) =>
        LeavingScope.now(tester.element(find.byKey(Key('screen-$stage'))));
    await tester.pumpWidget(_app('table', {}, build: build));
    expect(going('table'), isFalse);
    await tester.pumpWidget(_app('night', {}, build: build));
    expect((going('table'), going('night')), (true, false));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(_app('table', {}, build: build));
    expect((going('table'), going('night')), (false, true));
  });

  testWidgets('a screen in a switcher that itself goes is told so, and so is '
      'one that is coming in there', (tester) async {
    const inner = Key('inner');
    Widget build(String outer, String stage) => _app(
      outer,
      {},
      build: (outer) => outer == 'table'
          ? SceneSwitcher<String>(
              stage: stage,
              changeBetween: (_, _) => PhaseChange.crossfade,
              child: SizedBox.expand(key: ValueKey((inner, stage))),
            )
          : const SizedBox.expand(),
    );
    bool going(String stage) =>
        LeavingScope.now(tester.element(find.byKey(ValueKey((inner, stage)))));
    await tester.pumpWidget(build('table', 'one'));
    expect(going('one'), isFalse);
    await tester.pumpWidget(build('table', 'two'));
    expect((going('one'), going('two')), (true, false));
    await tester.pumpWidget(build('night', 'two'));
    expect((going('one'), going('two')), (true, true));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(build('table', 'two'));
    expect(going('two'), isFalse);
  });

  group('a slow frame that brings a screen eats none of the change', () {
    const slow = Duration(milliseconds: 300);
    const step = Duration(milliseconds: 20);

    /// A screen that takes [slow] of the phone's time the first time it is
    /// built.
    Widget heavy(WidgetTester tester, String stage, List<String> built) =>
        Builder(
          key: Key('screen-$stage'),
          builder: (context) {
            if (!built.contains(stage)) {
              built.add(stage);
              if (stage != 'table') {
                (tester.binding as AutomatedTestWidgetsFlutterBinding)
                    .elapseBlocking(slow);
              }
            }
            return const SizedBox.expand();
          },
        );

    Duration clock(WidgetTester tester, String stage) {
      final scope = ChangeScope.maybeOf(
        tester.element(find.byKey(Key('screen-$stage'))),
      )!;
      return scope.change!.length * scope.clock.value;
    }

    Future<void> slowly(
      WidgetTester tester,
      String to, {
      bool still = false,
      Duration late = Duration.zero,
    }) async {
      final built = <String>[];
      Widget build(String stage) => heavy(tester, stage, built);
      await tester.pumpWidget(_app('table', {}, still: still, build: build));
      await tester.pumpWidget(
        _app(to, {}, still: still, late: late, build: build),
      );
    }

    for (final (to, change) in [
      ('night', _nightfall),
      ('wait', PhaseChange.crossfade),
    ]) {
      testWidgets('table to $to: every step of it is drawn, from its '
          'start, and it lasts as long as ever', (tester) async {
        await slowly(tester, to);
        expect(clock(tester, to), Duration.zero);
        for (var at = step; at < change.length; at += step) {
          await tester.pump(step);
          expect(
            clock(tester, to).inMilliseconds,
            closeTo(at.inMilliseconds, 1),
          );
          expect(find.byKey(const Key('screen-table')), findsOneWidget);
        }
        await tester.pump(step * 2);
        await tester.pump();
        expect(find.byKey(const Key('screen-table')), findsNothing);
        expect(tester.hasRunningAnimations, isFalse);
      });
    }

    testWidgets('a phone that comes late sees the whole landing', (
      tester,
    ) async {
      await slowly(tester, 'late', late: step);
      final lands = _landsLate.landsAt.inMilliseconds;
      expect(clock(tester, 'late').inMilliseconds, closeTo(lands, 1));
      await tester.pump(step);
      expect(clock(tester, 'late').inMilliseconds, closeTo(lands + 20, 1));
    });

    for (final (frame, screen) in [('night', 'night'), ('wait', 'talk')]) {
      testWidgets('$screen landing slowly in the held frame of $frame, the '
          'change goes on from where it was', (tester) async {
        final built = <String>[];
        Widget wait(String stage) => SizedBox.expand(key: Key('wait-$stage'));
        Widget build(String stage) => heavy(tester, stage, built);
        await tester.pumpWidget(_app('table', {}, build: build));
        await tester.pumpWidget(_app(frame, {}, held: true, build: wait));
        await tester.pump(step * 3);
        await tester.pumpWidget(_app(screen, {}, build: build));
        expect(clock(tester, screen).inMilliseconds, closeTo(60, 1));
        for (final at in [80, 100, 120]) {
          await tester.pump(step);
          expect(clock(tester, screen).inMilliseconds, closeTo(at, 1));
        }
        expect(find.byKey(const Key('screen-table')), findsOneWidget);
      });
    }

    testWidgets('the phone\'s time of day set back in it holds nothing up', (
      tester,
    ) async {
      var day = DateTime(2026, 12, 24, 21);
      await withClock(Clock(() => day), () async {
        await slowly(tester, 'night');
        day = day.subtract(const Duration(hours: 1));
        for (final at in [20, 40, 60]) {
          await tester.pump(step);
          expect(clock(tester, 'night').inMilliseconds, closeTo(at, 1));
        }
      });
    });

    testWidgets('refused, it runs back from where it is with nothing '
        'skipped or waited for', (tester) async {
      final built = <String>[];
      Widget build(String stage) => heavy(tester, stage, built);
      await tester.pumpWidget(_app('table', {}, build: build));
      await tester.pumpWidget(_app('night', {}, build: build));
      await tester.pump(step * 5);
      await tester.pumpWidget(_app('table', {}, build: build));
      await tester.pump(step * 2);
      expect(clock(tester, 'night').inMilliseconds, closeTo(60, 1));
      await tester.pump(step * 4);
      await tester.pump();
      expect(find.byKey(const Key('screen-night')), findsNothing);
    });

    testWidgets('with reduce motion it is still a cut', (tester) async {
      await slowly(tester, 'night', still: true);
      expect(find.byKey(const Key('screen-table')), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
