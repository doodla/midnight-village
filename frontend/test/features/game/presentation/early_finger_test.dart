import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_card.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/mock_http_client.dart';
import '../../../helpers/shell_setup.dart';

// The own card lies open as the night ends, and a finger lands on it, or where
// "You" was, while the talk loads, comes in, or has just come: the card stays
// until that finger lifts, and then goes.

Finder get _face => find.byType(HeldFace);

/// When the night ends, in ms after the first finger landed.
const _ends = 300;

/// The talk's own `/me/` (null: as the night ends) and the finger's landing,
/// in ms after the night ended: while the talk loads, during the change, and
/// in the talk's first 0.4 s. A finger that lands before a frame has shown the
/// change is still the night's.
const _times = [(900, 140), (null, 140), (null, 350), (900, 1000)];

final _plays = [
  for (final times in _times)
    for (final onYou in [false, true]) (times, onYou),
];

/// One game: the first finger on the own card for [first] ms, a second from
/// [lands] to [lifts] after the night's end. Events come between two frames
/// [frame] ms apart, each with its own time. What went wrong, or null.
Future<String?> _play(
  WidgetTester tester, {
  required String role,
  required int frame,
  required bool still,
  required int first,
  required int? reads,
  required int lands,
  required bool onYou,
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
  final you = tester.getCenter(find.byType(OwnNightCard));
  final one = await tester.createGesture(pointer: 901);
  final two = await tester.createGesture(pointer: 902);
  Duration at(int ms) => Duration(milliseconds: 5000 + ms);
  HeldReplies? held;
  Rect? card;
  final events = <(int, Future<void> Function())>[
    (0, () => one.down(you, timeStamp: at(0))),
    (first, () => one.up(timeStamp: at(first))),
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
        expect(card!.contains(you), isFalse);
        final there = onYou ? you : card.center;
        await two.down(there, timeStamp: at(_ends + lands));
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
  }
  final lifted = now;
  while (now - lifted < 3000) {
    await draw();
    final late = now - lifted > NightCardOver.goesIn.inMilliseconds + 3 * frame;
    if (late && tester.any(_face)) wrong ??= 'up after the lift';
  }
  expect(find.byType(TalkScreen), findsOneWidget);
  await s.close(tester);
  return wrong;
}

void main() {
  for (final role in ['villager', 'werewolf_pack']) {
    for (final frame in [16, 110]) {
      for (final still in [false, true]) {
        final how = '$role, a frame every $frame ms, reduce motion: $still';
        for (final (what, first, holds) in [
          ('a tap on a tapped card as the talk comes puts it away', 130, 80),
          ('a finger on a tapped card as the talk comes keeps it', 130, 1500),
        ]) {
          testWidgets('$what ($how)', (tester) async {
            final wrong = <String>[];
            for (final ((reads, lands), onYou) in _plays) {
              final bad = await _play(
                tester,
                role: role,
                frame: frame,
                still: still,
                first: first,
                reads: reads,
                lands: lands,
                onYou: onYou,
                lifts: lands + holds,
              );
              if (bad != null) {
                wrong.add('read $reads, lands $lands, on You $onYou: $bad');
              }
            }
            expect(wrong, isEmpty);
          });
        }

        testWidgets('the finger of the night lifts while a second one is on '
            'the card: the second decides ($how)', (tester) async {
          final wrong = <String>[];
          for (final ((reads, lands), onYou) in _plays) {
            final bad = await _play(
              tester,
              role: role,
              frame: frame,
              still: still,
              first: _ends + lands + 100,
              reads: reads,
              lands: lands,
              onYou: onYou,
              lifts: lands + 700,
            );
            if (bad != null) {
              wrong.add('read $reads, lands $lands, on You $onYou: $bad');
            }
          }
          expect(wrong, isEmpty);
        });
      }
    }
  }
}
