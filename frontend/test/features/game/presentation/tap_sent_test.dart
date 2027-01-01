// 04, 06, 08 and 09: a phone never looks ready, voted or chosen until the
// server has the tap (first-time play spec, rule 8). On its way the button
// stays down under its own words; lost it says "Try again" over what it
// sends; the tick, the red target, the count and this player's own hourglass
// wait for the answer.

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/said.dart';
import '../../../helpers/sent_screens.dart';
import '../../../helpers/shell_setup.dart';

/// The thickness of the main button's paper, which it sinks by.
const _edge = 5.0;

/// The button's box on the screen, wherever its paper is drawn.
Rect _box(WidgetTester tester) => tester.getRect(sentButton.last);

/// How far the button's words are drawn under where they rest.
double _sunk(WidgetTester tester, String words, double rest) =>
    tester
        .getTopLeft(
          find.descendant(of: sentButton.last, matching: find.text(words)),
        )
        .dy -
    rest;

/// [screen]'s tap is answered with the recorded [answer], [values] changed.
void _answerWith(
  ShellSetup s,
  SentScreen screen,
  String answer,
  Map<String, dynamic> values,
) => s.http.answer(
  'POST',
  '/onuw/games/${s.gameId}${screen.path}',
  withValues(ContractSamples.map('http/game/$answer'), values),
);

/// The answer in, and the first frame drawn with it.
Future<void> _nextFrame(WidgetTester tester) async {
  await tester.pump(fingerFrame);
  await tester.pump();
}

void main() {
  for (final screen in sentScreens) {
    group('$screen', () {
      testWidgets('a tap: the button stays down under its own words, nothing '
          'running, until the answer; then it is done at once', (tester) async {
        final s = await openSent(tester, screen);
        final waited = waitedFor(tester);
        expect(waited, hourglassDrawn(tester));
        final running = tester.binding.transientCallbackCount;
        final box = _box(tester);
        final words = tester
            .getTopLeft(
              find.descendant(
                of: sentButton.last,
                matching: find.text(screen.words),
              ),
            )
            .dy;
        final answers = holdAnswers(s, screen);
        s.answerPost(screen.path, screen.answer);
        // 09's seal is pressed on and the slip comes up from under it, once.
        final answered = screen.name == '09' ? 18 : 6;
        await pressLikeAFinger(tester, sentButton.last);
        for (var i = 0; i < 60; i++) {
          expectHeld(tester, screen);
          expect(waitedFor(tester), waited, reason: 'the own hourglass');
          if (i > answered) {
            expect(
              tester.binding.transientCallbackCount,
              lessThanOrEqualTo(running),
              reason: 'nothing runs while it waits',
            );
          }
          await tester.pump(fingerFrame);
        }
        expect(tester.getSemantics(sentButton.last).value, SpokenCopy.working);
        final sunk = _sunk(tester, screen.words, words);
        expect(sunk, closeTo(_edge, 0.01), reason: 'by its own edge');
        for (final tag in find.byType(NameTag).evaluate()) {
          final its = tester.getRect(find.byWidget(tag.widget));
          expect(
            its.overlaps(box.shift(Offset(0, sunk))),
            isFalse,
            reason: 'over ${(tag.widget as NameTag).name}',
          );
        }

        answers.releaseAll();
        await _nextFrame(tester);
        expectDone(tester);
        await s.settle(tester);
        expect(hourglassDrawn(tester), isFalse, reason: 'gone, not fading');
        await tester.pump(Motion.quick);
        expect(downOf(tester), closeTo(screen.stays ? 1 : 0, 0.001));
        expect(_box(tester), box, reason: 'the button has not moved');
        expect(s.posts(screen.path), 1);
        await s.close(tester);
      });

      testWidgets('a second tap while it is down does nothing: one request', (
        tester,
      ) async {
        final s = await openSent(tester, screen);
        final answers = holdAnswers(s, screen);
        s.answerPost(screen.path, screen.answer);
        await pressLikeAFinger(tester, sentButton.last);
        await pressLikeAFinger(tester, sentButton.last);
        await pressLikeAFinger(tester, sentButton.last);
        expectHeld(tester, screen);
        answers.releaseAll();
        await s.settle(tester);
        expect(s.posts(screen.path), 1);
        expectDone(tester);
        await s.close(tester);
      });

      testWidgets('lost: it comes up and says "Try again", and stays so while '
          'it is sent again by itself; it lands with no second tap', (
        tester,
      ) async {
        final s = await openSent(tester, screen);
        final box = _box(tester);
        s.failPost(screen.path);
        await pressLikeAFinger(tester, sentButton.last);
        await s.settle(tester);
        expectLost(tester, screen);
        expect(_box(tester), box, reason: 'the button has not moved');

        // The line comes back: it goes again, and is lost again.
        s.socket(connected: false);
        await tester.pump();
        s.socket(connected: true);
        for (var i = 0; i < 30; i++) {
          await tester.pump(fingerFrame);
          expectLost(tester, screen);
        }

        s.answerPost(screen.path, screen.answer);
        await tester.pump(testHealTiming.maxRetry * 2);
        await s.settle(tester);
        expectDone(tester);
        await s.close(tester);
      });

      testWidgets('lost, then "Try again": down under those words, sent at '
          'once, the same request', (tester) async {
        final s = await openSent(tester, screen);
        s.failPost(screen.path);
        await pressLikeAFinger(tester, sentButton.last);
        await s.settle(tester);
        expectLost(tester, screen);
        final body = s.lastBody(screen.path);

        final answers = holdAnswers(s, screen);
        await tester.pump(testHealTiming.maxRetry);
        s.answerPost(screen.path, screen.answer);
        final sent = s.posts(screen.path);
        await pressLikeAFinger(tester, sentButton.last);
        expect(s.posts(screen.path), sent + 1, reason: 'at once');
        expect(s.lastBody(screen.path), body);
        for (var i = 0; i < 20; i++) {
          await tester.pump(fingerFrame);
          expect(downOf(tester), 1);
          expect(buttonSays(BannerCopy.tryAgain), isTrue);
          expect(doneSigns(tester), isEmpty);
        }
        await pressLikeAFinger(tester, sentButton.last);
        expect(s.posts(screen.path), sent + 1, reason: 'one request');
        answers.releaseAll();
        stopHolding(s, screen);
        await s.settle(tester);
        expectDone(tester);
        await s.close(tester);
      });

      testWidgets('lost, "Try again", lost again: up once more', (
        tester,
      ) async {
        final s = await openSent(tester, screen);
        s.failPost(screen.path);
        await pressLikeAFinger(tester, sentButton.last);
        await s.settle(tester);
        await pressLikeAFinger(tester, sentButton.last);
        await s.settle(tester);
        expectLost(tester, screen);
        await s.close(tester);
      });

      testWidgets('the stage ends while the button is down: the next screen, '
          'and no word of the tap', (tester) async {
        final s = await openSent(tester, screen);
        final answers = holdAnswers(s, screen);
        s.failPost(screen.path);
        await pressLikeAFinger(tester, sentButton.last);
        await tester.pump(Motion.press);
        expectHeld(tester, screen);

        s.answerMe(recordedMe(screen.next));
        if (screen.nextScreen == AppScreen.end) s.answerResults();
        s.ws.addServerEvent(ContractSamples.map('ws/game/${screen.event}'));
        await s.settle(tester);
        answers.releaseAll();
        await s.settle(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(s.screenOn(tester), screen.nextScreen);
        expect(find.text(BannerCopy.tryAgain), findsNothing);
        expect(said(BannerCopy.notSent), findsNothing);
        expect(tester.takeException(), isNull);
        await s.close(tester);
      });

      testWidgets('the line drops with the tap unsent: nothing says done, and '
          'back on the line it lands with no second tap', (tester) async {
        final s = await openSent(tester, screen);
        s
          ..failPost(screen.path)
          ..failMe()
          ..socket(connected: false);
        await tester.pump();
        await pressLikeAFinger(tester, sentButton.last);
        for (var i = 0; i < 40; i++) {
          await tester.pump(fingerFrame);
          expect(doneSigns(tester), isEmpty);
        }
        await s.settle(tester);
        expectLost(tester, screen);

        s
          ..answerPost(screen.path, screen.answer)
          ..answerMe(recordedMe(screen.after ?? screen.me))
          ..socket(connected: true);
        await tester.pump(testHealTiming.maxRetry * 2);
        await s.settle(tester);
        expect(find.text(BannerCopy.tryAgain), findsNothing);
        await s.close(tester);
      });

      testWidgets('reduced motion: down and up with nothing moving between', (
        tester,
      ) async {
        final s = await openSent(tester, screen, still: true);
        final answers = holdAnswers(s, screen);
        s.answerPost(screen.path, screen.answer);
        await pressLikeAFinger(tester, sentButton.last);
        final seen = <double>{};
        for (var i = 0; i < 20; i++) {
          seen.add(downOf(tester));
          await tester.pump(fingerFrame);
        }
        expect(seen, {1.0});
        answers.releaseAll();
        await _nextFrame(tester);
        expectDone(tester);
        expect(downOf(tester), screen.stays ? 1 : 0);
        await s.close(tester);
      });
    });
  }

  testWidgets('on every screen, in every frame from the tap to the answer '
      '(on its way, lost, going again, tried again), nothing says it is '
      'done', (tester) async {
    for (final screen in sentScreens) {
      final s = await openSent(tester, screen);
      Future<void> frames(int count, String step) async {
        for (var i = 0; i < count; i++) {
          await tester.pump(fingerFrame);
          expect(doneSigns(tester), isEmpty, reason: '$screen, $step');
        }
      }

      final answers = holdAnswers(s, screen);
      s.failPost(screen.path);
      await pressLikeAFinger(tester, sentButton.last);
      await frames(10, 'on its way');
      answers.releaseAll();
      stopHolding(s, screen);
      await frames(40, 'lost');
      final again = holdAnswers(s, screen);
      await frames(10, 'going again by itself');
      await pressLikeAFinger(tester, sentButton.last);
      await frames(10, 'tried again');
      s.answerPost(screen.path, screen.answer);
      again.releaseAll();
      stopHolding(s, screen);
      await s.settle(tester);
      expectDone(tester);
      await s.close(tester);
    }
  });

  group('08, ready taken back', () {
    final screen = sentScreens[2];

    Future<ShellSetup> ready(WidgetTester tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_talk_ready'),
        learned: Cue.values.toSet(),
        before: (s) => s.answerNightResultsSeen(),
      );
      await s.settle(tester);
      expect(plaqueOf(tester).phase, ButtonPhase.on);
      return s;
    }

    final tick = find.descendant(
      of: sentButton.last,
      matching: find.byType(PaperMark),
    );

    /// Down with its tick, its own words over the true count; [lost], with
    /// "Try again" over what is tried in their place.
    void stillReady(WidgetTester tester, {bool lost = false}) {
      expect(plaqueOf(tester).phase, ButtonPhase.on);
      expect(buttonSays('1 of 5 ready'), !lost);
      expect(waitedFor(tester), isFalse);
      expect(buttonSays(BannerCopy.tryAgain), lost);
      expect(buttonSays('Take it back'), lost);
      expect(tick, findsOneWidget);
      expect(downOf(tester), 1);
    }

    void answerOff(ShellSetup s) => _answerWith(s, screen, 'ready_talk_off', {
      // The recorded one is another player's.
      'progress': recordedMe(screen.me)['progress'],
    });

    testWidgets('it still says ready, held down, until the server has it', (
      tester,
    ) async {
      final s = await ready(tester);
      final rest = tester.getTopLeft(find.text('1 of 5 ready')).dy;
      final answers = holdAnswers(s, screen);
      answerOff(s);
      await pressLikeAFinger(tester, sentButton.last);
      for (var i = 0; i < 30; i++) {
        stillReady(tester);
        expect(downOf(tester), 1);
        await tester.pump(fingerFrame);
      }
      expect(
        _sunk(tester, '1 of 5 ready', rest),
        closeTo(0, 0.01),
        reason: 'it was down already',
      );
      await pressLikeAFinger(tester, sentButton.last);
      expect(s.posts('/ready/'), 1);
      answers.releaseAll();
      await _nextFrame(tester);
      expect(plaqueOf(tester).phase, ButtonPhase.ready);
      expect(buttonSays('Ready to vote'), isTrue);
      expect(waitedFor(tester), isTrue);
      await s.settle(tester);
      expect((s.lastBody('/ready/') as Map)['ready'], isFalse);
      await s.close(tester);
    });

    testWidgets('lost, it stays down with its tick in every frame, "Try '
        'again" over what it tries, as tall as before; lost a second time the '
        'same; a tap sends the same again, and it is up once it lands', (
      tester,
    ) async {
      final s = await ready(tester);
      final box = _box(tester);
      s.failPost('/ready/');
      for (var time = 1; time <= 2; time++) {
        await pressLikeAFinger(tester, sentButton.last);
        for (var i = 0; i < 40; i++) {
          expect(downOf(tester), 1, reason: 'lost $time, frame $i');
          expect(tick, findsOneWidget, reason: 'lost $time, frame $i');
          await tester.pump(fingerFrame);
        }
        await s.settle(tester);
        stillReady(tester, lost: true);
        expect(_box(tester), box);
        final node = tester.getSemantics(sentButton.last);
        expect(node.label, 'Try again, take it back');
        expect(node.value, SpokenCopy.isPressed);
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        expect(said(BannerCopy.notSent), findsNothing);
        await tester.pump(testHealTiming.maxRetry);
      }
      final body = s.lastBody('/ready/');
      final answers = holdAnswers(s, screen);
      await tester.pump(testHealTiming.maxRetry);
      answerOff(s);
      await pressLikeAFinger(tester, sentButton.last);
      expect(downOf(tester), 1);
      stillReady(tester, lost: true);
      expect(s.lastBody('/ready/'), body);
      answers.releaseAll();
      stopHolding(s, screen);
      await s.settle(tester);
      expect(buttonSays('Ready to vote'), isTrue);
      expect(tick, findsNothing);
      expect(downOf(tester), closeTo(0, 0.001));
      await s.close(tester);
    });

    testWidgets('lost, sent again by itself and lost again: "Try again" in '
        'every frame, until it lands with no second tap', (tester) async {
      final s = await ready(tester);
      s.failPost('/ready/');
      await pressLikeAFinger(tester, sentButton.last);
      await s.settle(tester);
      s.socket(connected: false);
      await tester.pump();
      s.socket(connected: true);
      for (var i = 0; i < 30; i++) {
        await tester.pump(fingerFrame);
        stillReady(tester, lost: true);
      }
      answerOff(s);
      await tester.pump(testHealTiming.maxRetry * 2);
      await s.settle(tester);
      expect(buttonSays('Ready to vote'), isTrue);
      expect(find.text(BannerCopy.tryAgain), findsNothing);
      await s.close(tester);
    });
  });

  group(
    '08, a double tap is one tap, the answer in between the two or not',
    () {
      final screen = sentScreens[2];

      /// The finger comes down at the time [at] and lifts 40 ms later.
      Future<void> press(WidgetTester tester, Duration at) async {
        final finger = await tester.createGesture();
        await finger.down(tester.getCenter(sentButton.last), timeStamp: at);
        await tester.pump(const Duration(milliseconds: 40));
        await finger.up(timeStamp: at + const Duration(milliseconds: 40));
        await tester.pump();
      }

      for (final (gap, back) in const [
        (60, false),
        (120, false),
        (200, false),
        (299, false),
        (300, true),
        (301, true),
        (600, true),
      ]) {
        testWidgets('$gap ms from finger down to finger down: '
            '${back ? 'taken back at once' : 'still ready'}', (tester) async {
          final s = await openSent(tester, screen);
          s.answerPost('/ready/', screen.answer);
          const first = Duration(seconds: 9);
          await press(tester, first);
          await tester.pump(Duration(milliseconds: gap - 40));
          expect(plaqueOf(tester).phase, ButtonPhase.on, reason: 'answered');
          _answerWith(s, screen, 'ready_talk_off', {
            'progress': recordedMe(screen.me)['progress'],
          });
          await press(tester, first + Duration(milliseconds: gap));
          expect(s.posts('/ready/'), back ? 2 : 1);
          await _nextFrame(tester);
          expect(
            plaqueOf(tester).phase,
            back ? ButtonPhase.ready : ButtonPhase.on,
          );

          // The next press, whenever it comes, is a tap of its own.
          if (!back) {
            await press(tester, first + kDoubleTapTimeout);
            expect((s.lastBody('/ready/') as Map)['ready'], isFalse);
            expect(s.posts('/ready/'), 2);
          }
          await s.settle(tester);
          await s.close(tester);
        });
      }

      for (final (what, at) in const [
        ('that carry no time', Duration.zero),
        ('that all carry the same time', Duration(seconds: 9)),
      ]) {
        testWidgets('touches $what are each a tap, never a double', (
          tester,
        ) async {
          final s = await openSent(tester, screen);
          s.answerPost('/ready/', screen.answer);
          await press(tester, at);
          await tester.pump(const Duration(seconds: 1));
          expect(plaqueOf(tester).phase, ButtonPhase.on);
          await press(tester, at);
          expect((s.lastBody('/ready/') as Map)['ready'], isFalse);
          expect(s.posts('/ready/'), 2);
          await s.settle(tester);
          await s.close(tester);
        });
      }

      testWidgets('a screen reader takes it back at once', (tester) async {
        final reader = tester.ensureSemantics();
        final s = await openSent(tester, screen);
        s.answerPost('/ready/', screen.answer);
        await pressLikeAFinger(tester, sentButton.last);
        await _nextFrame(tester);
        expect(plaqueOf(tester).phase, ButtonPhase.on);
        final node = tester.getSemantics(sentButton.last);
        node.owner!.performAction(node.id, SemanticsAction.tap);
        await tester.pump();
        expect((s.lastBody('/ready/') as Map)['ready'], isFalse);
        reader.dispose();
        await s.settle(tester);
        await s.close(tester);
      });
    },
  );

  group('08, a finger on "Try again" as the phone\'s own sending lands under '
      'it: the tap means what it meant when the finger came down', () {
    final screen = sentScreens[2];

    for (final back in [false, true]) {
      testWidgets(back ? 'ready taken back' : 'ready', (tester) async {
        final s = await ShellSetup.pump(
          tester,
          recordedMe(back ? 'me_talk_ready' : screen.me),
          learned: Cue.values.toSet(),
          before: (s) => s.answerNightResultsSeen(),
        );
        await s.settle(tester);
        s.failPost('/ready/');
        await pressLikeAFinger(tester, sentButton.last);
        await s.settle(tester);
        expect(buttonSays(BannerCopy.tryAgain), isTrue);
        final body = s.lastBody('/ready/') as Map;
        expect(body['ready'], !back);

        if (back) {
          _answerWith(s, screen, 'ready_talk_off', {
            'progress': recordedMe(screen.me)['progress'],
          });
        } else {
          s.answerPost('/ready/', 'game/ready_talk');
        }
        final finger = await tester.startGesture(tester.getCenter(sentButton));
        await tester.pump(testHealTiming.maxRetry * 2);
        await s.settle(tester);
        final landed = back ? ButtonPhase.ready : ButtonPhase.on;
        expect(plaqueOf(tester).phase, landed, reason: 'landed under it');
        final sent = s.posts('/ready/');
        await finger.up();
        await s.settle(tester);
        expect(s.posts('/ready/'), sent, reason: 'the lift sends nothing');
        expect(s.lastBody('/ready/'), body);
        expect(plaqueOf(tester).phase, landed);
        expect(downOf(tester), closeTo(back ? 0 : 1, 0.001));

        // The next tap is a new one.
        await pressLikeAFinger(tester, sentButton.last);
        expect((s.lastBody('/ready/') as Map)['ready'], back);
        await s.settle(tester);
        await s.close(tester);
      });
    }
  });

  group('09, the names', () {
    final screen = sentScreens[3];
    VoteSlip row(WidgetTester tester, String name) =>
        tester.widget<VoteSlip>(find.widgetWithText(VoteSlip, name).first);

    testWidgets('the chosen name stays lifted and is no red target, sending '
        'and lost', (tester) async {
      final s = await openSent(tester, screen);
      s.failPost('/vote/');
      await pressLikeAFinger(tester, sentButton.last);
      for (var i = 0; i < 40; i++) {
        expect(row(tester, 'Cleo').picked, isTrue);
        expect(row(tester, 'Cleo').sealed, isFalse);
        await tester.pump(fingerFrame);
      }
      expectLost(tester, screen);
      await s.close(tester);
    });

    testWidgets(
      'a draft during confirmation stays local until explicitly changed',
      (tester) async {
        final s = await openSent(tester, screen);
        final answers = holdAnswers(s, screen);
        s.answerPost('/vote/', 'game/vote_locked');
        await pressLikeAFinger(tester, sentButton.last);
        await pressLikeAFinger(tester, voteRow('Ben'));
        await tester.pump();
        expect(row(tester, 'Ben').picked, isTrue);
        expect(buttonSays('Change to Ben'), isTrue);
        expect(s.posts('/vote/'), 1);
        answers.releaseAll();
        await s.settle(tester);
        expect(s.posts('/vote/'), 1);
        expect(row(tester, 'Cleo').sealed, isTrue);
        expect(buttonSays('Change to Ben'), isTrue);
        await s.close(tester);
      },
    );

    testWidgets('a changed vote beats a late answer to the original', (
      tester,
    ) async {
      final s = await openSent(tester, screen);
      final answers = holdAnswers(s, screen);
      s.answerPost('/vote/', 'game/vote_locked');
      await pressLikeAFinger(tester, sentButton.last);
      final first = (s.lastBody('/vote/') as Map)['asked'] as int;
      await pressLikeAFinger(tester, voteRow('Ben'));
      await tester.pump();
      _answerWith(s, screen, 'vote_locked', {'target_player_id': 28});
      await pressLikeAFinger(tester, sentButton.last);
      await tester.pump();
      expect(s.posts('/vote/'), 2);
      expect((s.lastBody('/vote/') as Map)['asked'], greaterThan(first));
      answers.release(1);
      await s.settle(tester);
      expect(row(tester, 'Ben').sealed, isTrue);
      answers.releaseAll();
      await s.settle(tester);
      expect(row(tester, 'Ben').sealed, isTrue);
      expect(row(tester, 'Cleo').sealed, isFalse);
      await s.close(tester);
    });

    testWidgets('lost, another name can be picked and voted for in its place; '
        'back on the first it is "Try again"', (tester) async {
      final s = await openSent(tester, screen);
      s.failPost('/vote/');
      await pressLikeAFinger(tester, sentButton.last);
      await s.settle(tester);
      await pressLikeAFinger(tester, voteRow('Ben'));
      await tester.pump(Motion.settle);
      expect(buttonSays('Vote for Ben'), isTrue);
      await pressLikeAFinger(tester, voteRow('Cleo'));
      await tester.pump(Motion.settle);
      expectLost(tester, screen);
      await pressLikeAFinger(tester, voteRow('Ben'));
      await tester.pump(Motion.settle);
      final answers = holdAnswers(s, screen);
      await tester.pump(testHealTiming.maxRetry);
      _answerWith(s, screen, 'vote_locked', {'target_player_id': 28});
      await pressLikeAFinger(tester, sentButton.last);
      expect((s.lastBody('/vote/') as Map)['target_player_id'], 28);
      expect(buttonSays('Vote for Ben'), isTrue);
      expect(downOf(tester), 1);
      expect(doneSigns(tester), isEmpty);
      answers.releaseAll();
      stopHolding(s, screen);
      await s.settle(tester);
      expect(row(tester, 'Ben').sealed, isTrue);
      await s.close(tester);
    });

    testWidgets('a change of vote: the seal stays on the name the server has; '
        'lost, a tap on that name gives it again', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_voting_locked'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.failPost('/vote/');
      await pressLikeAFinger(tester, voteRow('Ben'));
      await tester.pump(Motion.settle);
      expect(buttonSays('Change to Ben'), isTrue);
      await pressLikeAFinger(tester, sentButton.last);
      for (var i = 0; i < 40; i++) {
        expect(row(tester, 'Cleo').sealed, isTrue);
        expect(row(tester, 'Ben').sealed, isFalse);
        expect(row(tester, 'Ben').picked, isTrue);
        expect(plaqueOf(tester).phase, ButtonPhase.ready);
        await tester.pump(fingerFrame);
      }
      expect(buttonSays(BannerCopy.tryAgain), isTrue);
      expect(find.bySemanticsLabel('Try again, change to Ben'), findsOne);

      final answers = holdAnswers(s, screen);
      await tester.pump(testHealTiming.maxRetry);
      s.answerPost('/vote/', 'game/vote_locked');
      await pressLikeAFinger(tester, voteRow('Cleo'));
      expect((s.lastBody('/vote/') as Map)['target_player_id'], 29);
      expect(plaqueOf(tester).phase, ButtonPhase.ready);
      expect(plaqueOf(tester).tap.held, isTrue);
      expect(row(tester, 'Cleo').sealed, isTrue);
      answers.releaseAll();
      stopHolding(s, screen);
      await s.settle(tester);
      expect(row(tester, 'Cleo').sealed, isTrue);
      expect(plaqueOf(tester).phase, ButtonPhase.done);
      await s.close(tester);
    });

    testWidgets('a lost pick, "Try again" pressed: the notice goes while it is '
        'sent again, and is back if that is lost too', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_voting_unpicked'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.failPost('/vote/');
      await pressLikeAFinger(tester, voteRow('Cleo'));
      await s.settle(tester);
      for (final lands in [false, true]) {
        expect(said(BannerCopy.notSent), findsOneWidget);
        final answers = holdAnswers(s, screen);
        if (lands) s.answerPost('/vote/', 'game/vote_repicked');
        final sent = s.posts('/vote/');
        await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
        expect(s.posts('/vote/'), greaterThan(sent));
        for (var i = 0; i < 20; i++) {
          expect(said(BannerCopy.notSent), findsNothing);
          expect(find.text(BannerCopy.tryAgain), findsNothing);
          expect(row(tester, 'Cleo').picked, isTrue);
          expect(buttonSays('Vote for Cleo'), isTrue);
          await tester.pump(fingerFrame);
        }
        answers.releaseAll();
        stopHolding(s, screen);
        await s.settle(tester);
      }
      expect(said(BannerCopy.notSent), findsNothing);
      await s.close(tester);
    });

    testWidgets('a lost pick (no vote yet) keeps its lantern until it lands, '
        'through its own sendings', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_voting_unpicked'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.failPost('/vote/');
      await pressLikeAFinger(tester, voteRow('Cleo'));
      await s.settle(tester);
      s.socket(connected: false);
      await tester.pump();
      s.socket(connected: true);
      for (var i = 0; i < 30; i++) {
        await tester.pump(fingerFrame);
        expect(said(BannerCopy.notSent), findsOneWidget);
        expect(buttonSays('Vote for Cleo'), isTrue);
      }
      s.answerPost('/vote/', 'game/vote_repicked');
      await tester.pump(testHealTiming.maxRetry * 2);
      await s.settle(tester);
      expect(said(BannerCopy.notSent), findsNothing);
      await s.close(tester);
    });
  });
}
