import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_card.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/shell_setup.dart';

// A finger has just come down on the own night card as the talk comes, and
// the night never showed it: whenever that card opens, in the talk's first
// frame too, it goes as the finger lifts. Put back at once, the finger finds
// none.

Finder get _face => find.byType(HeldFace);

/// When the talk is told, in ms after the finger landed: round the hold
/// (120 ms), the frames a slow phone takes to get there counted in.
final _told = [for (var ms = 14; ms <= 130; ms += 12) ms];

/// One game. Events come between two frames [frame] ms apart, after the
/// timers, as a busy browser hands them over, each with its own time. How long
/// the card outlived the last lift, or null when the night had shown it or it
/// never opened.
Future<Duration?> _play(
  WidgetTester tester, {
  required String role,
  required int lift,
  required int told,
  required int frame,
  required bool again,
  required bool still,
}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_$role'),
    learned: Cue.values.toSet(),
    disableAnimations: still,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  final you = tester.getCenter(find.byType(OwnNightCard));
  final first = await tester.createGesture(pointer: 901);
  final second = await tester.createGesture(pointer: 902);
  Duration at(int ms) => Duration(milliseconds: 5000 + ms);
  final back = lift + 40;
  final last = again ? back + 500 : lift;
  final events = <(int, Future<void> Function())>[
    (0, () => first.down(you, timeStamp: at(0))),
    (lift, () => first.up(timeStamp: at(lift))),
    if (again) ...[
      (back, () => second.down(you, timeStamp: at(back))),
      (last, () => second.up(timeStamp: at(last))),
    ],
    (
      told,
      () async => s
        ..answerMe(recordedMe('me_discussion_choose_$role'))
        ..resume(),
    ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  final step = Duration(milliseconds: frame);
  var now = 0;
  Future<void> draw() async {
    s.waited += step;
    await tester.pump(step);
    now += frame;
  }

  var opened = false;
  var night = true;
  var shownAtNight = false;
  while (events.isNotEmpty) {
    while (events.isNotEmpty && events.first.$1 <= now) {
      await events.removeAt(0).$2();
    }
    await draw();
    night = night && !tester.any(find.byType(TalkScreen));
    opened = opened || tester.any(_face);
    shownAtNight = shownAtNight || night && tester.any(_face);
  }
  final lifted = now;
  while (tester.any(_face) && now - lifted < 3000) {
    await draw();
  }
  final stayed = Duration(milliseconds: now - lifted);
  expect(find.byType(TalkScreen), findsOneWidget);
  await s.close(tester);
  return opened && !shownAtNight ? stayed : null;
}

void main() {
  for (final role in ['villager', 'werewolf_pack']) {
    for (final frame in [16, 110]) {
      for (final still in [false, true]) {
        testWidgets('a card that opens as the talk comes goes as the finger '
            'lifts ($role, a frame every $frame ms, reduce motion: $still)', (
          tester,
        ) async {
          var opened = 0;
          final stayed = <String>[];
          for (final (again, lift) in [(false, 220), (true, 160)]) {
            for (final told in _told) {
              final time = await _play(
                tester,
                role: role,
                lift: lift,
                told: told,
                frame: frame,
                again: again,
                still: still,
              );
              if (time == null) continue;
              opened++;
              if (time.inMilliseconds >
                  NightCardOver.goesIn.inMilliseconds + 3 * frame) {
                stayed.add(
                  'told at $told ms, lifted at $lift ms'
                  '${again ? ', put back for 500 ms' : ''}',
                );
              }
            }
          }
          expect(opened, isPositive);
          expect(stayed, isEmpty);
        });
      }
    }
  }
}
