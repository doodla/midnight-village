import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_card.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';

import '../../../helpers/mock_http_client.dart';
import '../../../helpers/shell_setup.dart';

// A finger that landed at any moment round `HoldToReveal.holdDelay` before its
// screen goes, so in some of them the hold opens in the change's first frame.

const _frame = Duration(milliseconds: 16);

/// How long before what follows [_lands] puts its finger down.
const _ahead = Duration(milliseconds: 60);

const _night = 'me_choose_prompt_werewolf_pack';
const _talk = 'me_discussion_choose_werewolf_pack';

Finder get _own => find.byType(OwnNightCard);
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

/// The talk's own `/me/`, held back until released.
HeldReplies _loads(ShellSetup s) {
  s.answerPost('/ready/', 'game/ready_talk');
  return s.http.hold(method: 'GET', path: '/onuw/games/${s.gameId}/me/');
}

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

/// A finger comes down on [what], [_ahead] of what follows.
Future<TestGesture> _lands(WidgetTester tester, Finder what) async {
  final finger = await tester.startGesture(tester.getCenter(what));
  await tester.pump(_ahead);
  return finger;
}

/// [frames] go by, never with two cards.
Future<void> _run(
  WidgetTester tester,
  ShellSetup s, {
  required int frames,
}) async {
  for (var i = 0; i < frames; i++) {
    await _step(tester, s);
    expect(tester.widgetList(_face).length, lessThan(2));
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

/// What makes a finger just down no hold.
final _noHold = <String, Future<void> Function(TestGesture)>{
  'lifted': (finger) => finger.up(timeStamp: const Duration(milliseconds: 100)),
  'slid off': (finger) => finger.moveBy(const Offset(0, -60)),
  'cancelled': (finger) => finger.cancel(),
};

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
      for (var ms = 40; ms <= 128; ms += 4) {
        testWidgets('the finger down $ms ms before and kept there: one card '
            'from its hold until the lift (reduce motion: $still)', (
          tester,
        ) async {
          final s = await _at(tester, _night, still: still);
          final you = tester.getCenter(_own);
          final finger = await tester.startGesture(you);
          await tester.pump(Duration(milliseconds: ms));
          _comes(s, _talk);
          var held =
              Duration(milliseconds: ms) + await _until(tester, s, TalkScreen);
          for (; !tester.any(_face); held += _frame) {
            expect(held, lessThan(HoldToReveal.holdDelay + _frame * 2));
            await _step(tester, s);
          }
          expect(held, greaterThanOrEqualTo(HoldToReveal.holdDelay));
          if (!still && ms < 120) {
            expect(tester.getCenter(_face), you, reason: 'its start');
          }
          await _shows(tester, s, findsOneWidget, frames: 600);
          expect(find.byType(NightScreen), findsNothing);
          await finger.up();
          await _goes(tester, s);
          expect(tester.takeException(), isNull);
          await s.close(tester);
        });
      }

      for (final MapEntry(key: how, value: ends) in _noHold.entries) {
        for (final loads in [false, true]) {
          testWidgets('the finger down 60 ms before, $how at 100 ms: never a '
              'card (reduce motion: $still, the talk loads: $loads)', (
            tester,
          ) async {
            final s = await _at(tester, _night, still: still);
            final talk = loads ? _loads(s) : null;
            final finger = await tester.startGesture(tester.getCenter(_own));
            await tester.pump(const Duration(milliseconds: 60));
            _comes(s, _talk);
            final took = await _until(tester, s, loads ? TalkWait : TalkScreen);
            expect(took, lessThan(const Duration(milliseconds: 40)));
            await _shows(tester, s, findsNothing, frames: 1);
            await tester.pump(const Duration(milliseconds: 40) - took - _frame);
            await ends(finger);
            await _shows(tester, s, findsNothing, frames: 30);
            talk?.releaseAll();
            await _shows(tester, s, findsNothing, frames: 300);
            expect(find.byType(TalkScreen), findsOneWidget);
            if (how == 'slid off') await finger.up();
            await _shows(tester, s, findsNothing, frames: 60);
            expect(tester.takeException(), isNull);
            await s.close(tester);
          });
        }
      }

      testWidgets('the finger down 60 ms before, the talk still loading as its '
          'hold is reached: one card with it, until the lift (reduce motion: '
          '$still)', (tester) async {
        final s = await _at(tester, _night, still: still);
        final talk = _loads(s);
        final finger = await tester.startGesture(tester.getCenter(_own));
        await tester.pump(const Duration(milliseconds: 60));
        _comes(s, _talk);
        await _until(tester, s, TalkWait);
        await _shows(tester, s, findsNothing, frames: 36);
        talk.releaseAll();
        await _until(tester, s, TalkScreen);
        expect(_face, findsNothing);
        await _run(tester, s, frames: 5);
        await _shows(tester, s, findsOneWidget, frames: 300);
        await finger.up();
        await _goes(tester, s);
        expect(tester.takeException(), isNull);
        await s.close(tester);
      });

      testWidgets('a finger down 60 ms before on another card, kept there: '
          'never a card (reduce motion: $still)', (tester) async {
        final s = await _at(tester, _night, still: still);
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(FaceDownCard).first),
        );
        await tester.pump(const Duration(milliseconds: 60));
        _comes(s, _talk);
        await _until(tester, s, TalkScreen);
        await _shows(tester, s, findsNothing, frames: 300);
        await finger.up();
        await _shows(tester, s, findsNothing, frames: 60);
        await s.close(tester);
      });

      testWidgets('let go of in mid-change, it goes there and then (reduce '
          'motion: $still)', (tester) async {
        final s = await _at(tester, _night, still: still);
        final finger = await tester.startGesture(tester.getCenter(_own));
        await tester.pump(const Duration(milliseconds: 400));
        _comes(s, _talk);
        await _until(tester, s, TalkScreen);
        await _shows(tester, s, findsOneWidget, frames: 20);
        await finger.up(timeStamp: const Duration(milliseconds: 800));
        await _step(tester, s);
        await _shows(tester, s, findsNothing, frames: 200);
        await s.close(tester);
      });

      testWidgets('let go of, touched again and lifted as the talk comes, all '
          'in one frame: My night is shut and opens on a hold (reduce motion: '
          '$still)', (tester) async {
        final s = await _at(tester, _night, still: still);
        final you = tester.getCenter(_own);
        final first = await tester.startGesture(you);
        await tester.pump(const Duration(milliseconds: 400));
        expect(_face, findsOneWidget);
        _comes(s, _talk);
        await tester.idle();
        await first.up(timeStamp: const Duration(milliseconds: 430));
        final again = await tester.createGesture(pointer: 77);
        await again.down(you, timeStamp: const Duration(milliseconds: 431));
        expect(find.byType(TalkScreen), findsNothing);
        await _step(tester, s);
        expect(find.byType(TalkScreen), findsOneWidget);
        await again.up(timeStamp: const Duration(milliseconds: 480));
        await _run(tester, s, frames: 300);
        final note = find.byType(SealedNote);
        expect(tester.widget<SealedNote>(note).open, isFalse);
        final hold = await tester.startGesture(tester.getCenter(note));
        await _run(tester, s, frames: 25);
        expect(find.byType(MyNightPanel), findsOneWidget);
        await hold.up();
        await s.close(tester);
      });

      for (final loads in [false, true]) {
        for (final ms in [110, 119, 121, 130, 140, 200, 250]) {
          testWidgets('lifted at $ms ms, past the hold with no frame between: '
              'never a card (reduce motion: $still, the talk loads: $loads)', (
            tester,
          ) async {
            final s = await _at(tester, _night, still: still);
            final talk = loads ? _loads(s) : null;
            final finger = await _lands(tester, _own);
            _comes(s, _talk);
            final took = await _until(tester, s, loads ? TalkWait : TalkScreen);
            final handled = Duration(milliseconds: max(ms, 120) + 2);
            await tester.binding.delayed(handled - _ahead - took);
            await finger.up(timeStamp: Duration(milliseconds: ms));
            await _shows(tester, s, findsNothing, frames: 60);
            talk?.releaseAll();
            await _shows(tester, s, findsNothing, frames: 300);
            expect(find.byType(TalkScreen), findsOneWidget);
            await s.close(tester);
          });
        }
      }

      testWidgets('the page blocked past the hold, a frame, then the lift it '
          'kept back: never a card (reduce motion: $still)', (tester) async {
        final s = await _at(tester, _night, still: still);
        final finger = await _lands(tester, _own);
        _comes(s, _talk);
        await _until(tester, s, TalkScreen);
        (tester.binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(
          const Duration(milliseconds: 150),
        );
        await tester.pump(Duration.zero);
        await _shows(tester, s, findsNothing, frames: 1);
        await finger.up(timeStamp: const Duration(milliseconds: 110));
        await _shows(tester, s, findsNothing, frames: 300);
        await s.close(tester);
      });

      for (final before in [false, true]) {
        testWidgets('the page blocked until just before the hold, '
            '${before ? 'then the talk' : 'the talk just up'}, a frame on '
            'time, then the lift it kept back: never a card (reduce motion: '
            '$still)', (tester) async {
          final s = await _at(tester, _night, still: still);
          final finger = await _lands(tester, _own);
          _comes(s, _talk);
          var down = _ahead;
          if (!before) down += await _until(tester, s, TalkScreen);
          const blockedTo = Duration(milliseconds: 110);
          (tester.binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(
            blockedTo - down,
          );
          if (before) await _until(tester, s, TalkScreen);
          // The lift comes 32 ms after the page is free: LiftFirst.quiet is 40.
          await _shows(tester, s, findsNothing, frames: before ? 1 : 2);
          await finger.up(timeStamp: const Duration(milliseconds: 80));
          await _shows(tester, s, findsNothing, frames: 300);
          expect(find.byType(TalkScreen), findsOneWidget);
          await s.close(tester);
        });
      }

      for (final loads in [false, true]) {
        testWidgets('a late card goes as the finger lifts, 220 ms after it '
            'landed (reduce motion: $still, the talk loads: $loads)', (
          tester,
        ) async {
          final s = await _at(tester, _night, still: still);
          final talk = loads ? _loads(s) : null;
          final finger = await _lands(tester, _own);
          _comes(s, _talk);
          final took = await _until(tester, s, loads ? TalkWait : TalkScreen);
          talk?.releaseAll();
          final left = const Duration(milliseconds: 160) - took;
          await _run(tester, s, frames: left.inMilliseconds ~/ 16);
          expect(_face, findsOneWidget);
          await finger.up(timeStamp: const Duration(milliseconds: 220));
          await _goes(tester, s);
          await _shows(tester, s, findsNothing, frames: 300);
          expect(find.byType(TalkScreen), findsOneWidget);
          await s.close(tester);
        });
      }

      testWidgets('lifted at 220 ms while the talk loads: never a card (reduce '
          'motion: $still)', (tester) async {
        final s = await _at(tester, _night, still: still);
        final talk = _loads(s);
        final finger = await _lands(tester, _own);
        _comes(s, _talk);
        await _until(tester, s, TalkWait);
        await _shows(tester, s, findsNothing, frames: 9);
        await finger.up(timeStamp: const Duration(milliseconds: 220));
        await _shows(tester, s, findsNothing, frames: 30);
        talk.releaseAll();
        await _shows(tester, s, findsNothing, frames: 300);
        expect(find.byType(TalkScreen), findsOneWidget);
        await s.close(tester);
      });

      for (var after = 0; after < 8; after++) {
        testWidgets('the talk is read $after frames after it was named, about '
            'as the hold is reached: one card (reduce motion: $still)', (
          tester,
        ) async {
          final s = await _at(tester, _night, still: still);
          final talk = _loads(s);
          final finger = await _lands(tester, _own);
          _comes(s, _talk);
          await _until(tester, s, TalkWait);
          await _run(tester, s, frames: after);
          talk.releaseAll();
          await _run(tester, s, frames: 10);
          await _shows(tester, s, findsOneWidget, frames: 300);
          await finger.up();
          await _goes(tester, s);
          await s.close(tester);
        });
      }

      testWidgets('the vote comes before the hold is reached: never a card '
          '(reduce motion: $still)', (tester) async {
        final s = await _at(tester, 'me_choose_prompt_villager', still: still);
        final finger = await tester.startGesture(tester.getCenter(_own));
        _comes(s, 'me_discussion_choose_villager');
        var held = await _until(tester, s, TalkScreen);
        _comes(s, 'me_voting_unpicked');
        held += await _until(tester, s, VoteScreen);
        expect(held, lessThan(HoldToReveal.holdDelay));
        await _shows(tester, s, findsNothing, frames: 300);
        await finger.up();
        await s.close(tester);
      });

      for (final loads in [false, true]) {
        testWidgets('the app is left before the hold is reached, the lift '
            'lost: never a card (reduce motion: $still, the talk loads: '
            '$loads)', (tester) async {
          final s = await _at(tester, _night, still: still);
          final talk = loads ? _loads(s) : null;
          final finger = await _lands(tester, _own);
          _comes(s, _talk);
          await _until(tester, s, loads ? TalkWait : TalkScreen);
          tester.binding
            ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
            ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await _shows(tester, s, findsNothing, frames: 30);
          talk?.releaseAll();
          await _shows(tester, s, findsNothing, frames: 300);
          expect(find.byType(TalkScreen), findsOneWidget);
          await finger.up();
          await s.close(tester);
        });
      }

      testWidgets('another finger opens My night before the hold is reached: '
          'never a card (reduce motion: $still)', (tester) async {
        final s = await _at(tester, _night, still: still);
        final finger = await tester.startGesture(tester.getCenter(_own));
        _comes(s, _talk);
        await _until(tester, s, TalkScreen);
        final other = await tester.startGesture(
          tester.getCenter(find.byType(SealedNote)),
        );
        await _step(tester, s);
        await other.up(timeStamp: _frame);
        await _step(tester, s);
        await _step(tester, s);
        expect(find.byType(MyNightPanel), findsOneWidget);
        await _shows(tester, s, findsNothing, frames: 300);
        await finger.up();
        await s.close(tester);
      });

      testWidgets('opened by a tap, covered as the app is left while the talk '
          'loads: it is not back with it (reduce motion: $still)', (
        tester,
      ) async {
        final s = await _at(tester, _night, still: still);
        final finger = await tester.startGesture(tester.getCenter(_own));
        await _step(tester, s);
        await finger.up(timeStamp: _frame);
        await _run(tester, s, frames: 3);
        expect(_face, findsOneWidget);
        final talk = _loads(s);
        _comes(s, _talk);
        await _until(tester, s, TalkWait);
        expect(_face, still ? findsNothing : findsOneWidget);
        tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await _step(tester, s);
        await _shows(tester, s, findsNothing, frames: 10);
        talk.releaseAll();
        await _shows(tester, s, findsNothing, frames: 300);
        expect(find.byType(TalkScreen), findsOneWidget);
        await s.close(tester);
      });
    }

    for (final lifts in [false, true]) {
      testWidgets('the talk still loads: it stays on the board, and is '
          '${lifts ? 'gone once let go of' : 'handed on in one frame'}', (
        tester,
      ) async {
        final s = await _at(tester, _night);
        final finger = await tester.startGesture(tester.getCenter(_own));
        await tester.pump(const Duration(milliseconds: 400));
        final loads = _loads(s);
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
      Focus.of(tester.element(_own)).requestFocus();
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

  for (final still in [false, true]) {
    testWidgets('06 to the vote, the finger down 60 ms before and kept there: '
        'never a card (reduce motion: $still)', (tester) async {
      final s = await _at(tester, 'me_choose_prompt_villager', still: still);
      final finger = await tester.startGesture(tester.getCenter(_own));
      await tester.pump(const Duration(milliseconds: 60));
      _comes(s, 'me_voting_unpicked');
      await _until(tester, s, VoteScreen);
      await _shows(tester, s, findsNothing, frames: 200);
      await finger.up();
      await _shows(tester, s, findsNothing, frames: 30);
      await s.close(tester);
    });
  }

  testWidgets('its board gone under a held card and back, the card is not '
      'taken for open as the talk comes', (tester) async {
    final s = await _at(tester, _night, still: true);
    final held = await tester.startGesture(tester.getCenter(_own));
    await _run(tester, s, frames: 25);
    expect(_face, findsOneWidget);
    s
      ..answerMe({...recordedMe(_night), 'action_prompt': null})
      ..resume();
    await _run(tester, s, frames: 20);
    expect(_own, findsNothing);
    await held.up();
    _comes(s, _night);
    await _run(tester, s, frames: 20);
    final finger = await _lands(tester, _own);
    _comes(s, _talk);
    await _until(tester, s, TalkScreen);
    expect(_face, findsNothing);
    await finger.up(timeStamp: const Duration(milliseconds: 100));
    await _shows(tester, s, findsNothing, frames: 300);
    await s.close(tester);
  });
}
