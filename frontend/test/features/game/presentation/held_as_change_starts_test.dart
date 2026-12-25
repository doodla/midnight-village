import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_card.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';

import '../../../helpers/shell_setup.dart';

// A finger that landed at any moment round `HoldToReveal.holdDelay` before its
// screen goes, so in some of them the hold opens in the change's first frame.

const _frame = Duration(milliseconds: 16);

const _night = 'me_choose_prompt_werewolf_pack';
const _talk = 'me_discussion_choose_werewolf_pack';

Finder get _face => find.byType(HeldFace);

Future<ShellSetup> _at(
  WidgetTester tester,
  String me, {
  bool still = false,
}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe(me),
    learned: Cue.values.toSet(),
    disableAnimations: still,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  return s;
}

void _comes(ShellSetup s, String me) => s
  ..answerMe(recordedMe(me))
  ..resume();

/// One frame, on the phone's clock too.
Future<void> _step(WidgetTester tester, ShellSetup s) async {
  s.waited += _frame;
  await tester.pump(_frame);
}

/// Frame by frame until [screen] is there; how long it took.
Future<Duration> _until(WidgetTester tester, ShellSetup s, Type screen) async {
  var took = Duration.zero;
  while (!tester.any(find.byType(screen))) {
    expect(took, lessThan(const Duration(seconds: 2)), reason: '$screen');
    await _step(tester, s);
    took += _frame;
  }
  return took;
}

/// [faces] in this frame and in each of the next [frames].
Future<void> _shows(
  WidgetTester tester,
  ShellSetup s,
  Matcher faces, {
  required int frames,
}) async {
  for (var i = 0; i < frames; i++) {
    expect(_face, faces, reason: 'frame $i');
    await _step(tester, s);
  }
}

/// Let go of, it goes into My night, one card all the way, and is not back.
Future<void> _goes(WidgetTester tester, ShellSetup s) async {
  for (var ran = Duration.zero; tester.any(_face); ran += _frame) {
    expect(_face, findsOneWidget);
    expect(ran, lessThan(NightCardOver.goesIn + _frame * 3));
    await _step(tester, s);
  }
  await _shows(tester, s, findsNothing, frames: 60);
}

void main() {
  group('04 to 06, the card in the hand', () {
    for (var ms = 80; ms <= 128; ms += 4) {
      testWidgets('the finger down $ms ms before', (tester) async {
        final s = await _at(tester, 'me_look_ready');
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(FaceDownCard)),
        );
        await tester.pump(Duration(milliseconds: ms));
        _comes(s, 'me_choose_prompt_seer');
        var up = false;
        var gone = Duration.zero;
        for (var i = 0; i < 200; i++) {
          await tester.pump(_frame);
          final face = tester.any(_face);
          if (!tester.any(find.byType(NightScreen))) {
            up = face;
            continue;
          }
          // Up before the change, the card in the hand turns back.
          final turning = up && gone <= HoldToReveal.flip * 2;
          if (!turning) expect(face, isFalse, reason: '$gone into it');
          gone += _frame;
        }
        expect(gone, greaterThan(Duration.zero));
        expect(find.byType(YourCardScreen), findsNothing);
        await finger.up();
        await tester.pump(const Duration(seconds: 1));
        expect(_face, findsNothing);
        expect(tester.takeException(), isNull);
        await s.close(tester);
      });
    }
  });

  group('06 to the talk, You', () {
    for (final still in [false, true]) {
      for (var ms = 80; ms <= 128; ms += 4) {
        testWidgets(
          'the finger down $ms ms before: open by the first frame, it '
          'stays until the lift, else it never opens (reduce motion: $still)',
          (tester) async {
            final s = await _at(tester, _night, still: still);
            final finger = await tester.startGesture(
              tester.getCenter(find.byType(OwnNightCard)),
            );
            await tester.pump(Duration(milliseconds: ms));
            _comes(s, _talk);
            final held =
                Duration(milliseconds: ms) +
                await _until(tester, s, TalkScreen);
            final open = held >= HoldToReveal.holdDelay;
            await _shows(
              tester,
              s,
              open ? findsOneWidget : findsNothing,
              frames: 600,
            );
            expect(find.byType(NightScreen), findsNothing);
            await finger.up();
            await _goes(tester, s);
            expect(tester.takeException(), isNull);
            await s.close(tester);
          },
        );
      }

      testWidgets('let go of in mid-change, it goes there and then (reduce '
          'motion: $still)', (tester) async {
        final s = await _at(tester, _night, still: still);
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(OwnNightCard)),
        );
        await tester.pump(const Duration(milliseconds: 400));
        _comes(s, _talk);
        await _until(tester, s, TalkScreen);
        await _shows(tester, s, findsOneWidget, frames: 20);
        await finger.up(timeStamp: const Duration(milliseconds: 800));
        await _step(tester, s);
        await _shows(tester, s, findsNothing, frames: 200);
        await s.close(tester);
      });
    }

    for (final lifts in [false, true]) {
      testWidgets('the talk still loads: it stays on the board, and is '
          '${lifts ? 'gone once let go of' : 'handed on in one frame'}', (
        tester,
      ) async {
        final s = await _at(tester, _night);
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(OwnNightCard)),
        );
        await tester.pump(const Duration(milliseconds: 400));
        final loads = s.http.hold(
          method: 'GET',
          path: '/onuw/games/${s.gameId}/me/',
        );
        s.answerPost('/ready/', 'game/ready_talk');
        _comes(s, _talk);
        await _until(tester, s, TalkWait);
        await _shows(tester, s, findsOneWidget, frames: 40);
        if (lifts) {
          await finger.up(timeStamp: const Duration(milliseconds: 1200));
          await _step(tester, s);
          await _shows(tester, s, findsNothing, frames: 10);
        }
        expect(find.byType(NightScreen), findsOneWidget, reason: 'going');
        loads.releaseAll();
        await _shows(
          tester,
          s,
          lifts ? findsNothing : findsOneWidget,
          frames: 300,
        );
        expect(find.byType(TalkScreen), findsOneWidget);
        if (!lifts) await finger.up();
        await _goes(tester, s);
        await s.close(tester);
      });
    }

    testWidgets('opened by a key in the very frame the talk comes: drawn once, '
        'gone with the board', (tester) async {
      final s = await _at(tester, _night);
      Focus.of(tester.element(find.byType(OwnNightCard))).requestFocus();
      await _step(tester, s);
      _comes(s, _talk);
      await tester.idle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(find.byType(TalkScreen), findsNothing);
      await _step(tester, s);
      expect(find.byType(TalkScreen), findsOneWidget);
      while (tester.any(find.byType(NightScreen))) {
        expect(_face, findsOneWidget);
        await _step(tester, s);
      }
      await _shows(tester, s, findsNothing, frames: 300);
      await s.close(tester);
    });
  });

  testWidgets('06 to the vote: You, held, closes with its screen', (
    tester,
  ) async {
    final s = await _at(tester, 'me_choose_prompt_villager');
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(OwnNightCard)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(_face, findsOneWidget);
    _comes(s, 'me_voting_unpicked');
    await _until(tester, s, VoteScreen);
    expect(find.byType(NightScreen), findsOneWidget, reason: 'going');
    await _shows(tester, s, findsNothing, frames: 200);
    await finger.up();
    await _shows(tester, s, findsNothing, frames: 30);
    await s.close(tester);
  });
}
