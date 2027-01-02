import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_card.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';

import '../../../helpers/mock_http_client.dart';
import '../../../helpers/shell_setup.dart';

// The own card lies open as the night ends, and a finger lands on it, or where
// "You" was, while the talk loads, comes in, or has just come: the card stays
// until that finger lifts, and then goes. A finger on the envelope is the
// envelope's, where "You" was too.

Finder get _face => find.byType(HeldFace);
Finder get _night => find.byType(MyNightPanel);

enum _On { card, you, envelope, youAndEnvelope }

/// When the night ends, in ms after the first finger landed.
const _ends = 300;

/// The talk's own `/me/` (null: as the night ends) and the finger's landing,
/// in ms after the night ended: while the talk loads, during the change, and
/// in the talk's first 0.4 s. A finger that lands before a frame has shown the
/// change is still the night's.
const _times = [(900, 140), (null, 140), (null, 350), (900, 1000)];

final _plays = [
  for (final times in _times)
    for (final on in [_On.card, _On.you]) (times, on),
];

/// Each moment with one of the two places, the other one for the next [from].
List<((int?, int), _On)> _halfOf(int from) => [
  for (final (i, times) in _times.indexed)
    (times, (i + from).isEven ? _On.card : _On.you),
];

/// My night shown under the second finger, and at any time after its lift.
typedef _Seen = ({String? wrong, bool nightUnder, bool nightAfter});

/// One game: the first finger on the own card for [first] ms (null: no card is
/// out), a second from [lands] to [lifts] after the night's end. Events come
/// between two frames [frame] ms apart, each with its own time.
Future<_Seen> _play(
  WidgetTester tester, {
  required String role,
  required int frame,
  required bool still,
  required int? first,
  required int? reads,
  required int lands,
  required _On on,
  required int lifts,
}) async {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_$role'),
    learned: Cue.values.toSet(),
    disableAnimations: still,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  final own = tester.getRect(find.byType(OwnNightCard));
  final you = own.center;
  final one = await tester.createGesture(pointer: 901);
  final two = await tester.createGesture(pointer: 902);
  Duration at(int ms) => Duration(milliseconds: 5000 + ms);
  HeldReplies? held;
  Rect? card;
  final events = <(int, Future<void> Function())>[
    if (first != null) ...[
      (0, () => one.down(you, timeStamp: at(0))),
      (first, () => one.up(timeStamp: at(first))),
    ],
    (
      _ends,
      () async {
        if (reads != null) {
          final me = '/onuw/games/${s.gameId}/me/';
          held = s.http.hold(method: 'GET', path: me);
        }
        s
          ..answerMe(recordedMe('me_discussion_choose_$role'))
          ..resume();
      },
    ),
    if (reads != null) (_ends + reads, () async => held!.releaseAll()),
    (
      _ends + lands,
      () async {
        expect(card?.contains(you) ?? false, isFalse);
        Rect note() => tester.getRect(find.byType(SealedNote).last);
        final there = switch (on) {
          _On.card => card!,
          _On.you => own,
          _On.envelope => note(),
          _On.youAndEnvelope => note().intersect(own),
        };
        expect(there.isEmpty, isFalse);
        await two.down(there.center, timeStamp: at(_ends + lands));
      },
    ),
    (_ends + lifts, () => two.up(timeStamp: at(_ends + lifts))),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  final step = Duration(milliseconds: frame);
  var now = 0;
  Future<void> draw() async {
    s.waited += step;
    await tester.pump(step);
    now += frame;
  }

  String? wrong;
  var nightUnder = false;
  var nightAfter = false;
  while (events.isNotEmpty) {
    while (events.isNotEmpty && events.first.$1 <= now) {
      await events.removeAt(0).$2();
    }
    await draw();
    if (tester.any(_face)) card = tester.getRect(_face.first);
    final talks = tester.any(find.byType(TalkScreen));
    if (events.length == 1 && talks && !tester.any(_face)) {
      wrong ??= 'gone under the finger';
    }
    if (events.length == 1) nightUnder = tester.any(_night);
  }
  final lifted = now;
  while (now - lifted < 700) {
    await draw();
    nightAfter |= now - lifted > 2 * frame && tester.any(_night);
    final late = now - lifted > NightCardOver.goesIn.inMilliseconds + 3 * frame;
    if (late && tester.any(_face)) wrong ??= 'up after the lift';
  }
  expect(find.byType(TalkScreen), findsOneWidget);
  await s.close(tester);
  return (wrong: wrong, nightUnder: nightUnder, nightAfter: nightAfter);
}

void main() {
  for (final (role, frame, still) in [
    ('villager', 16, false),
    ('werewolf_pack', 16, true),
    ('werewolf_pack', 110, false),
    ('villager', 110, true),
  ]) {
    final how = '$role, a frame every $frame ms, reduce motion: $still';
    for (final (what, second, holds) in [
      ('a tap on a tapped card as the talk comes puts it away', false, 80),
      ('a finger on a tapped card as the talk comes keeps it', false, 1100),
      (
        'the finger of the night lifts while a second one is on the card: the '
            'second decides',
        true,
        700,
      ),
    ]) {
      testWidgets('$what ($how)', (tester) async {
        final wrong = <String>[];
        final plays = holds == 80 ? _plays : _halfOf(frame == 16 ? 0 : 1);
        for (final ((reads, lands), on) in plays) {
          final seen = await _play(
            tester,
            role: role,
            frame: frame,
            still: still,
            first: second ? _ends + lands + 100 : 130,
            reads: reads,
            lands: lands,
            on: on,
            lifts: lands + holds,
          );
          if (seen.wrong case final bad?) {
            wrong.add('read $reads, lands $lands, on $on: $bad');
          }
          if (seen.nightAfter) wrong.add('read $reads, lands $lands: My night');
        }
        expect(wrong, isEmpty);
      });
    }

    testWidgets('a touch on the envelope as the talk comes is the '
        "envelope's ($how)", (tester) async {
      final wrong = <String>[];
      for (final holds in [80, 700]) {
        Future<_Seen> touch(int lands, _On on, {bool card = true}) => _play(
          tester,
          role: role,
          frame: frame,
          still: still,
          first: card ? 130 : null,
          reads: null,
          lands: lands,
          on: on,
          lifts: lands + holds,
        );
        final tap = holds == 80;
        final bare = await touch(350, _On.youAndEnvelope, card: false);
        expect((bare.nightUnder, bare.nightAfter), (!tap, tap));
        for (final (lands, on) in [
          (350, _On.youAndEnvelope),
          (1400, _On.youAndEnvelope),
          (350, _On.envelope),
        ]) {
          final seen = await touch(lands, on);
          // A tap calls the card in, and opens nothing.
          if (seen.nightUnder != bare.nightUnder || seen.nightAfter) {
            wrong.add('lands $lands, holds $holds, on $on: $seen');
          }
        }
      }
      expect(wrong, isEmpty);
    });
  }

  testWidgets('of what the talk has to touch, only the envelope lies where '
      'You was', (tester) async {
    addTearDown(tester.view.reset);
    for (final size in const [Size(390, 844), Size(412, 915), Size(360, 640)]) {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_villager'),
        learned: Cue.values.toSet(),
        before: (s) => s.answerNightResultsSeen(),
      );
      await s.settle(tester);
      final own = tester.getRect(find.byType(OwnNightCard));
      s
        ..answerMe(recordedMe('me_discussion_choose_villager'))
        ..resume();
      await s.settle(tester);
      final touched = find.descendant(
        of: find.byType(TalkScreen),
        matching: find.byWidgetPredicate(
          (w) => w is GestureDetector && w.onTap != null,
        ),
      );
      final there = [
        for (final part in touched.evaluate())
          if (tester.getRect(find.byElementPredicate((e) => e == part))
              case final box when box.overlaps(own))
            box,
      ];
      expect(there, [tester.getRect(find.byType(SealedNote).last)]);
      await s.close(tester);
    }
  });

  testWidgets("a tap where You was before the night's hold opens the card "
      'leaves that hold alone', (tester) async {
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_villager'),
      learned: Cue.values.toSet(),
      before: (s) => s.answerNightResultsSeen(),
    );
    await s.settle(tester);
    final you = tester.getCenter(find.byType(OwnNightCard));
    Future<void> draw(int frames) async {
      for (var i = 0; i < frames; i++) {
        s.waited += const Duration(milliseconds: 8);
        await tester.pump(const Duration(milliseconds: 8));
      }
    }

    final one = await tester.startGesture(you, pointer: 901);
    s
      ..answerMe(recordedMe('me_discussion_choose_villager'))
      ..resume();
    while (!tester.any(find.byType(TalkScreen))) {
      await draw(1);
    }
    expect(_face, findsNothing);
    final two = await tester.startGesture(you, pointer: 902);
    await draw(1);
    await two.up();
    expect(_face, findsNothing);
    await draw(30);
    expect(_face, findsOneWidget);
    await one.up();
    await s.close(tester);
  });
}
