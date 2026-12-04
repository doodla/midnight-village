// The verbs of a declared change of phase (`PhaseChange`), each played by
// `SceneSwitcher` on toy screens of three named parts: what stays, the beats
// at their offsets with a stagger, the hold on the server's word (or on
// another screen it names) and the run back on its refusal, a phone that comes late, a change cut short by a touch
// or the next change, a control live once its screen is whole, a change played
// backwards, and reduce motion's one crossfade. The carried card's verbs are
// in `card_flight_carry_test.dart`.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../../helpers/finger.dart';

const _parts = <Object>['header', 'board', 'foot'];

Duration _ms(int ms) => Duration(milliseconds: ms);

/// A screen of three parts, each a button that says which it is.
class _Toy extends StatelessWidget {
  const _Toy(this.name, this.taps);

  final String name;
  final List<String> taps;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: Column(
      children: [
        for (final part in _parts)
          Expanded(
            child: ChangePart(
              name: part,
              child: SizedBox.expand(
                child: TextButton(
                  key: Key('$name-$part'),
                  onPressed: () => taps.add('$name-$part'),
                  child: Text('$name $part'),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

Widget _app(
  String stage,
  PhaseChange change, {
  List<String>? taps,
  bool held = false,
  Duration late = Duration.zero,
  bool still = false,
  PhaseChange Function(String from, String to)? between,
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
    changeBetween: between ?? (_, _) => change,
    child: _Toy(stage, taps ?? []),
  ),
);

PartLook _look(WidgetTester tester, String screen, Object part) {
  final box = tester.renderObject<RenderBox>(find.byKey(Key('$screen-$part')));
  RenderObject? node = box;
  while (node != null && node is! RenderPartedScreen) {
    node = node.parent;
  }
  final parted = node! as RenderPartedScreen;
  final centre = box.localToGlobal(
    box.size.center(Offset.zero),
    ancestor: parted,
  );
  return parted.lookAt(centre);
}

/// How much of [part] of [screen] is seen: every fade, and hidden, above it,
/// and its part.
double _shown(WidgetTester tester, String screen, Object part) {
  final finder = find.byKey(Key('$screen-$part'));
  if (finder.evaluate().isEmpty) return 0;
  var ink = _look(tester, screen, part).ink.clamp(0.0, 1.0);
  tester.element(finder).visitAncestorElements((element) {
    ink *= switch (element.widget) {
      Opacity(:final opacity) => opacity,
      FadeTransition(:final opacity) => opacity.value,
      Visibility(:final visible) => visible ? 1 : 0,
      _ => 1,
    };
    return true;
  });
  return ink;
}

bool _there(String screen) =>
    find.byKey(Key('$screen-board')).evaluate().isNotEmpty;

/// The leave, the carry and the land, each part 50 ms after the one before:
/// the header leaves over 0 to 100 ms, the board 50 to 150, the foot 100 to
/// 200; they land 200 to 300, 250 to 350, 300 to 400.
const _beats = PhaseChange(
  'beats',
  beats: [
    Beat.leave(
      length: Duration(milliseconds: 100),
      parts: _parts,
      stagger: Duration(milliseconds: 50),
    ),
    Beat.carry(
      at: Duration(milliseconds: 100),
      length: Duration(milliseconds: 200),
    ),
    Beat.land(
      at: Duration(milliseconds: 200),
      length: Duration(milliseconds: 100),
      parts: _parts,
      stagger: Duration(milliseconds: 50),
    ),
  ],
);

/// The whole screen lands over 0 to 100 ms while a card is carried to 300.
const _whole = PhaseChange(
  'whole',
  beats: [
    Beat.land(length: Duration(milliseconds: 100)),
    Beat.carry(length: Duration(milliseconds: 300)),
  ],
);

/// From `from` to `to` by [change], at its first frame.
Future<void> _change(
  WidgetTester tester,
  PhaseChange change, {
  List<String>? taps,
  bool held = false,
  Duration late = Duration.zero,
  bool still = false,
}) async {
  await tester.pumpWidget(_app('from', change, taps: taps, still: still));
  await tester.pumpWidget(
    _app('to', change, taps: taps, held: held, late: late, still: still),
  );
  await tester.pump();
}

void main() {
  test('a change is as long as its last beat; its landing starts at its '
      'first land beat', () {
    expect(_beats.length, _ms(400));
    expect(_beats.landsAt, _ms(200));
    expect(PhaseChange.crossfade.length, Motion.settle);
  });

  group('parts a screen marks', () {
    const marked = PhaseChange(
      'marked',
      lasts: Duration(milliseconds: 1000),
      beats: [
        Beat.leave(length: Duration(milliseconds: 100), parts: ['foot']),
        Beat.leave(
          at: Duration(milliseconds: 100),
          length: Duration(milliseconds: 200),
          parts: [Marked()],
          stagger: Duration(milliseconds: 50),
        ),
        Beat.land(length: Duration(milliseconds: 100), parts: ['foot']),
        Beat.land(
          at: Duration(milliseconds: 500),
          length: Duration(milliseconds: 200),
          parts: [Marked(upward: true, within: Duration(milliseconds: 100))],
        ),
      ],
    );
    const names = ['header', 'row', 'board', 'foot'];

    test('Marked: every part no other beat names, top down, each a '
        'stagger after the one above; a part named has its own beat', () {
      final runs = marked.runs(names, leaving: true);
      expect([for (final run in runs) run!.start], [0.1, 0.15, 0.2, 0]);
      expect(runs.last!.end, 0.1);
    });

    test('upward: bottom first, the starts spread within its length however '
        'many there are', () {
      final runs = marked.runs(names, leaving: false);
      final starts = [for (final run in runs) run!.start];
      expect(starts[3], 0, reason: 'the foot, its own beat');
      expect(starts[2], 0.5, reason: 'the lowest of the rest first');
      expect(starts[1], closeTo(0.5 + 0.1 / 3, 1e-5));
      expect(starts[0], closeTo(0.5 + 0.2 / 3, 1e-5));
    });

    test('a screen that marks none is one band, moved by the first beat of '
        'its kind that names parts', () {
      expect(marked.runs([null], leaving: true).single!.end, 0.1);
      expect(marked.runs([null], leaving: false).single!.start, 0);
      expect(_beats.runs([null], leaving: false).single!.start, 0.5);
    });
  });

  testWidgets('beats: each part leaves, then lands, in order, each 50 ms '
      'after the one before', (tester) async {
    await _change(tester, _beats);
    await tester.pump(_ms(75));
    final leaving = [for (final p in _parts) _shown(tester, 'from', p)];
    expect(leaving[0], lessThan(leaving[1]), reason: 'the header goes first');
    expect(leaving[1], lessThan(1));
    expect(leaving[2], 1, reason: 'the foot leaves from 100 ms');
    expect([for (final p in _parts) _shown(tester, 'to', p)], [0, 0, 0]);
    await tester.pump(_ms(200));
    expect([for (final p in _parts) _shown(tester, 'from', p)], [0, 0, 0]);
    final landing = [for (final p in _parts) _shown(tester, 'to', p)];
    expect(landing[0], greaterThan(landing[1]), reason: 'the header first');
    expect(landing[1], greaterThan(0));
    expect(landing[2], 0, reason: 'the foot lands from 300 ms');
    await tester.pump(_ms(126));
    await tester.pump();
    expect(_there('from'), isFalse);
    expect([for (final p in _parts) _shown(tester, 'to', p)], [1, 1, 1]);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a part stands up from its bottom edge as its paper back and '
      'cuts to its face for the last quarter; no picture of the screen is '
      'taken', (tester) async {
    const fold = PhaseChange(
      'fold',
      beats: [
        Beat.land(
          length: Duration(milliseconds: 200),
          parts: ['foot'],
          move: PartMove.fold,
        ),
      ],
    );
    await _change(tester, fold);
    await tester.pump(_ms(50));
    final look = _look(tester, 'to', 'foot');
    expect(look.height, inExclusiveRange(0, 1), reason: 'part way up');
    expect(look.alpha, 1, reason: 'a fold is not a fade');
    expect(look.face, isFalse, reason: 'its back, standing');
    expect(look.ink, 0, reason: 'nothing on its back to read or press');
    await tester.pump(_ms(110));
    final face = _look(tester, 'to', 'foot');
    expect(face.face, isTrue, reason: 'its face for the last quarter');
    expect(face.height, greaterThan(look.height));
    expect(find.byType(SnapshotWidget), findsNothing);
    await tester.pump(_ms(41));
    final rest = _look(tester, 'to', 'foot');
    expect((rest.height, rest.face, rest.ink), (1, true, 1), reason: 'at rest');
  });

  testWidgets('a part folds down toward its bottom edge, its face cut to its '
      'back after the first quarter', (tester) async {
    const fold = PhaseChange(
      'fold',
      beats: [
        Beat.leave(
          length: Duration(milliseconds: 200),
          parts: ['header'],
          move: PartMove.fold,
        ),
        Beat.land(
          at: Duration(milliseconds: 200),
          length: Duration(milliseconds: 100),
        ),
      ],
    );
    await _change(tester, fold);
    await tester.pump(_ms(20));
    final early = _look(tester, 'from', 'header');
    expect((early.face, early.alpha), (true, 1), reason: 'its face, folding');
    expect(early.height, inExclusiveRange(0, 1));
    await tester.pump(_ms(80));
    final late = _look(tester, 'from', 'header');
    expect(late.face, isFalse, reason: 'its back');
    expect(late.height, lessThan(early.height));
  });

  testWidgets('stays: a part drawn once, by the arriving screen, at rest '
      'from the first frame', (tester) async {
    const stays = PhaseChange(
      'stays',
      beats: [
        Beat.leave(length: Duration(milliseconds: 200), parts: ['board']),
        Beat.land(length: Duration(milliseconds: 200), parts: ['board']),
      ],
      stays: ['header'],
    );
    await _change(tester, stays);
    final header = find.byKey(const Key('to-header'));
    final rest = tester.getRect(header);
    for (var at = 0; at < 200; at += 20) {
      expect(_shown(tester, 'to', 'header'), 1, reason: '$at ms');
      expect(_shown(tester, 'from', 'header'), 0, reason: 'drawn once');
      expect(tester.getRect(header), rest);
      await tester.pump(_ms(20));
    }
  });

  group('hold', () {
    const halfway = PhaseChange(
      'held',
      beats: [Beat.land(length: Duration(milliseconds: 200))],
      holdAt: 0.5,
    );

    testWidgets('it goes to its hold on the arriving frame and stays there '
        'as long as the data does not come; the server\'s word finishes it', (
      tester,
    ) async {
      await _change(tester, halfway, held: true);
      await tester.pump(_ms(100));
      final held = _shown(tester, 'to', 'board');
      expect(held, inExclusiveRange(0, 1));
      await tester.pump(const Duration(seconds: 5));
      expect(_shown(tester, 'to', 'board'), held, reason: 'holding, still');
      expect(_there('from'), isTrue);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(_app('to', halfway));
      await tester.pump();
      await tester.pump(_ms(101));
      await tester.pump();
      expect(_there('from'), isFalse);
      expect(_shown(tester, 'to', 'board'), 1);
    });

    testWidgets('the server\'s word naming another screen: the change goes '
        'on from where it is and lands on that one', (tester) async {
      await _change(tester, halfway, held: true);
      await tester.pump(_ms(100));
      final held = _shown(tester, 'to', 'board');
      await tester.pumpWidget(_app('elsewhere', halfway));
      await tester.pump();
      expect(_there('to'), isFalse);
      expect(_shown(tester, 'elsewhere', 'board'), held);
      expect(_there('from'), isTrue, reason: 'still leaving');
      await tester.pump(_ms(101));
      await tester.pump();
      expect(_there('from'), isFalse);
      expect(_shown(tester, 'elsewhere', 'board'), 1);
    });

    testWidgets('the server\'s word naming a screen another change goes '
        'to: it settles on the held frame and plays that change from there', (
      tester,
    ) async {
      PhaseChange between(String from, String to) =>
          to == 'talk' ? _beats : halfway;
      await _change(tester, halfway, held: true);
      await tester.pump(_ms(100));
      await tester.pumpWidget(_app('talk', halfway, between: between));
      await tester.pump();
      expect(_there('from'), isFalse);
      expect(_shown(tester, 'to', 'board'), 1, reason: 'the frame, settled');
      expect(_shown(tester, 'talk', 'header'), 0, reason: 'the beats begin');
      await tester.pump(_ms(401));
      await tester.pump();
      expect(_there('to'), isFalse);
      expect([for (final p in _parts) _shown(tester, 'talk', p)], [1, 1, 1]);
    });

    testWidgets('at rest, held, the server\'s word naming another screen '
        'comes in in place, with no fade', (tester) async {
      await tester.pumpWidget(_app('to', halfway, held: true));
      await tester.pumpWidget(_app('board', halfway));
      await tester.pump();
      expect(_there('to'), isFalse);
      expect([for (final p in _parts) _shown(tester, 'board', p)], [1, 1, 1]);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('refused, it runs back from where it is to the screen it '
        'left', (tester) async {
      await _change(tester, halfway, held: true);
      await tester.pump(_ms(100));
      final held = _shown(tester, 'to', 'board');
      await tester.pumpWidget(_app('from', halfway));
      await tester.pump();
      expect(_shown(tester, 'to', 'board'), held, reason: 'from where it is');
      await tester.pump(_ms(50));
      expect(_shown(tester, 'to', 'board'), lessThan(held));
      await tester.pump(_ms(51));
      await tester.pump();
      expect(_there('to'), isFalse);
      expect(_shown(tester, 'from', 'board'), 1);
    });

    testWidgets('refused mid-move, the first touch settles it back and '
        'presses nothing (the arriving screen is still over the leaving '
        'one); the next one presses', (tester) async {
      final taps = <String>[];
      await _change(tester, halfway, taps: taps, held: true);
      await tester.pump(_ms(60));
      await tester.pumpWidget(_app('from', halfway, taps: taps));
      await tester.pump();
      final board = tester.getCenter(find.byKey(const Key('from-board')));
      await pressAtLikeAFinger(tester, board);
      expect(taps, isEmpty);
      expect(_there('to'), isFalse, reason: 'settled back');
      await pressAtLikeAFinger(tester, board);
      expect(taps, ['from-board']);
    });
  });

  group('late', () {
    testWidgets('a phone that comes late plays only the landing', (
      tester,
    ) async {
      await _change(tester, _beats, late: _ms(120));
      expect(
        [for (final p in _parts) _shown(tester, 'from', p)],
        [0, 0, 0],
        reason: 'what left before it came is gone',
      );
      expect(_shown(tester, 'to', 'header'), 0, reason: 'the landing, whole');
      await tester.pump(_ms(201));
      await tester.pump();
      expect(_there('from'), isFalse);
    });

    testWidgets('past the change\'s end it lands whole', (tester) async {
      await _change(tester, _beats, late: _ms(400));
      expect(_there('from'), isFalse);
      expect([for (final p in _parts) _shown(tester, 'to', p)], [1, 1, 1]);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('cut short', () {
    testWidgets('a tap on the arriving screen once it is whole is taken, and '
        'settles the change at once', (tester) async {
      final taps = <String>[];
      await _change(tester, _whole, taps: taps);
      await tester.pump(_ms(150));
      expect(_there('from'), isTrue, reason: 'the carry is still going');
      await pressLikeAFinger(tester, find.byKey(const Key('to-header')));
      expect(taps, ['to-header']);
      expect(_there('from'), isFalse);
      expect([for (final p in _parts) _shown(tester, 'to', p)], [1, 1, 1]);
    });

    testWidgets('the next change settles the one moving, and plays from the '
        'settled screen', (tester) async {
      await _change(tester, _beats);
      await tester.pump(_ms(150));
      await tester.pumpWidget(_app('next', _beats));
      await tester.pump();
      expect(_there('from'), isFalse);
      expect([for (final p in _parts) _shown(tester, 'to', p)], [1, 1, 1]);
      expect(_shown(tester, 'next', 'header'), 0);
      await tester.pump(_ms(401));
      await tester.pump();
      expect(_there('to'), isFalse);
      expect(_shown(tester, 'next', 'foot'), 1);
    });
  });

  for (final (change, at, part, taken) in [
    (_whole, 80, 'board', false),
    (_whole, 95, 'board', true),
    (_beats, 351, 'foot', false),
    (_beats, 351, 'board', true),
  ]) {
    testWidgets('act time: a control is live once its part is at full ink '
        '(within half a step of 255) and at rest, not before: '
        '${change.name}, $at ms in, the $part '
        '${taken ? 'takes' : 'does not take'} a tap', (tester) async {
      final taps = <String>[];
      await _change(tester, change, taps: taps);
      await tester.pump(_ms(at));
      final there = tester.getCenter(find.byKey(Key('to-$part')));
      await pressAtLikeAFinger(tester, there);
      expect(taps, taken ? ['to-$part'] : isEmpty);
    });
  }

  testWidgets('backwards: the declaration played from its end: what landed '
      'last leaves first, and the screen it brings comes back in as its '
      'parts left', (tester) async {
    final back = _beats.reversed;
    expect(back.backwards, isTrue);
    await _change(tester, back);
    expect([for (final p in _parts) _shown(tester, 'from', p)], [1, 1, 1]);
    expect([for (final p in _parts) _shown(tester, 'to', p)], [0, 0, 0]);
    await tester.pump(_ms(75));
    final going = [for (final p in _parts) _shown(tester, 'from', p)];
    expect(going[2], lessThan(going[1]), reason: 'the foot, last in, goes');
    expect(going[1], lessThan(going[0]));
    await tester.pump(_ms(326));
    await tester.pump();
    expect(_there('from'), isFalse);
    expect(_shown(tester, 'to', 'header'), 1);
  });

  group('reduce motion', () {
    testWidgets('one crossfade of the whole screen to the settled screen', (
      tester,
    ) async {
      const reduced = PhaseChange(
        'reduced',
        beats: [
          Beat.leave(length: Duration(milliseconds: 400), parts: _parts),
          Beat.land(length: Duration(milliseconds: 400), parts: _parts),
        ],
        reduced: Duration(milliseconds: 100),
      );
      await _change(tester, reduced, still: true);
      await tester.pump(_ms(50));
      final shown = [for (final p in _parts) _shown(tester, 'to', p)];
      expect(shown.toSet(), hasLength(1), reason: 'one fade, no beats');
      expect(shown.first, inExclusiveRange(0, 1));
      expect([for (final p in _parts) _shown(tester, 'from', p)], [1, 1, 1]);
      await tester.pump(_ms(51));
      await tester.pump();
      expect(_there('from'), isFalse);
    });

    testWidgets('none declared: a cut', (tester) async {
      await _change(tester, _beats, still: true);
      expect(_there('from'), isFalse);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
