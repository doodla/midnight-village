// A tap the server answers with 409: only `already_chosen` means it holds it.
// After every other one the button stays held until a `/me/` read since says
// what the server has, on every screen of [sentScreens], for every 409 that
// contract_samples/ has for its path.

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/said.dart';
import '../../../helpers/sent_screens.dart';
import '../../../helpers/shell_setup.dart';

/// Every recorded 409 to [path], without its `http/`.
List<String> _refusals(String path) => [
  for (final sample in ContractSamples.index)
    if (sample.isHttp &&
        sample.status == 409 &&
        sample.path == '/onuw/games/{game_id}$path')
      sample.name.replaceFirst('http/', ''),
];

String _code(String sample) =>
    ContractSamples.map('http/$sample')['code'] as String;

/// The one 409 that says the server holds the tap.
bool _stored(String sample) => _code(sample) == 'already_chosen';

HeldReplies _holdMe(ShellSetup s) =>
    s.http.hold(method: 'GET', path: '/onuw/games/${s.gameId}/me/');

void _meComes(ShellSetup s, HeldReplies held) {
  held.releaseAll();
  s.http.stopHolding(method: 'GET', path: '/onuw/games/${s.gameId}/me/');
}

/// Frames for half a second, each held and none done; nothing more is sent.
Future<void> _heldOn(WidgetTester tester, ShellSetup s, SentScreen on) async {
  final sent = s.posts(on.path);
  for (var i = 0; i < 30; i++) {
    expectHeld(tester, on);
    await tester.pump(fingerFrame);
  }
  expect(s.posts(on.path), sent, reason: 'nothing tries it again');
}

/// Up again under its own words, and a tap goes out.
Future<void> _asksAgain(
  WidgetTester tester,
  ShellSetup s,
  SentScreen on,
) async {
  await tester.pump(const Duration(milliseconds: 500));
  expect(downOf(tester), closeTo(0, 0.001), reason: 'up');
  expect(buttonSays(on.words), isTrue);
  expect(find.text(BannerCopy.tryAgain), findsNothing);
  expect(doneSigns(tester), isEmpty);
  final sent = s.posts(on.path);
  s.answerPost(on.path, on.answer);
  await pressLikeAFinger(tester, sentButton.last);
  expect(s.posts(on.path), sent + 1);
  await s.settle(tester);
  expectDone(tester);
}

void main() {
  test('each screen has a 409 recorded that stored nothing', () {
    for (final screen in sentScreens) {
      expect(
        _refusals(screen.path).where((r) => !_stored(r)),
        isNotEmpty,
        reason: '$screen',
      );
    }
  });

  for (final screen in sentScreens) {
    for (final refusal in _refusals(screen.path)) {
      group('$screen, $refusal', () {
        /// Tapped, and answered so while `/me/` is on its way ([server] sets
        /// what it will say).
        Future<(ShellSetup, HeldReplies)> tapped(
          WidgetTester tester, [
          void Function(ShellSetup s)? server,
        ]) async {
          final s = await openSent(tester, screen);
          s.answerPost(screen.path, refusal, status: 409);
          server?.call(s);
          final me = _holdMe(s);
          await pressLikeAFinger(tester, sentButton.last);
          await s.settle(tester);
          return (s, me);
        }

        if (_stored(refusal)) {
          testWidgets('the server has it: done at once', (tester) async {
            final (s, me) = await tapped(tester);
            expectDone(tester);
            _meComes(s, me);
            await s.close(tester);
          });
          return;
        }

        testWidgets('held, nothing done, until /me/ lands without the tap; '
            'then it asks again', (tester) async {
          final (s, me) = await tapped(tester);
          await _heldOn(tester, s, screen);
          _meComes(s, me);
          await s.settle(tester);
          await _asksAgain(tester, s, screen);
          await s.close(tester);
        });

        testWidgets('the stage has ended: held, then the next screen', (
          tester,
        ) async {
          final (s, me) = await tapped(tester, (s) {
            s.answerMe(recordedMe(screen.next));
            if (screen.nextScreen == AppScreen.end) s.answerResults();
          });
          await _heldOn(tester, s, screen);
          _meComes(s, me);
          await s.settle(tester);
          await tester.pump(const Duration(seconds: 1));
          expect(s.screenOn(tester), screen.nextScreen);
          expect(find.text(BannerCopy.tryAgain), findsNothing);
          await s.close(tester);
        });

        testWidgets('/me/ fails and fails: held under the lantern, and up '
            'when one lands', (tester) async {
          final (s, me) = await tapped(tester, (s) => s.failMe());
          _meComes(s, me);
          await s.settle(tester);
          await tester.pump(testHealTiming.maxRetry * 4);
          await s.settle(tester);
          expect(said(BannerCopy.offline), findsOneWidget);
          await _heldOn(tester, s, screen);

          s.answerMe(recordedMe(screen.me));
          await tester.pump(testHealTiming.maxRetry * 2);
          await s.settle(tester);
          expect(said(BannerCopy.offline), findsNothing);
          await _asksAgain(tester, s, screen);
          await s.close(tester);
        });

        for (final pressed in [true, false]) {
          testWidgets('lost before, and '
              '${pressed ? '"Try again" pressed' : 'sent again by itself'}: '
              'held, and no more "Try again"', (tester) async {
            final s = await openSent(tester, screen);
            s.failPost(screen.path);
            await pressLikeAFinger(tester, sentButton.last);
            await s.settle(tester);
            expectLost(tester, screen);

            final me = _holdMe(s);
            s.answerPost(screen.path, refusal, status: 409);
            if (pressed) await pressLikeAFinger(tester, sentButton.last);
            await tester.pump(testHealTiming.maxRetry * 2);
            await s.settle(tester);
            await tester.pump(fingerFrame * 10);
            await _heldOn(tester, s, screen);
            _meComes(s, me);
            await s.settle(tester);
            await _asksAgain(tester, s, screen);
            await s.close(tester);
          });
        }
      });
    }
  }

  for (final refusal in _refusals('/ready/')) {
    testWidgets('08, ready taken back, $refusal: it still says ready, held, '
        'until /me/ lands', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_talk_ready'),
        learned: Cue.values.toSet(),
        before: (s) => s.answerNightResultsSeen(),
      );
      await s.settle(tester);
      s.answerPost('/ready/', refusal, status: 409);
      final me = _holdMe(s);
      await pressLikeAFinger(tester, sentButton.last);
      await s.settle(tester);
      for (var i = 0; i < 30; i++) {
        expect(plaqueOf(tester).phase, ButtonPhase.on);
        if (buttonSays(BannerCopy.confirming)) {
          expect(buttonSays(TalkCopy.takeBack), isTrue);
        } else {
          expect(buttonSays('1 of 5 ready'), isTrue);
        }
        expect(downOf(tester), 1);
        await tester.pump(fingerFrame);
      }
      await tester.pump(const Duration(seconds: 1));
      expect(buttonSays(BannerCopy.confirming), isTrue);
      expect(buttonSays(TalkCopy.takeBack), isTrue);
      _meComes(s, me);
      await s.settle(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(buttonSays('1 of 5 ready'), isTrue);
      expect(plaqueOf(tester).phase, ButtonPhase.on);
      expect(downOf(tester), 1, reason: 'still ready');
      await s.close(tester);
    });
  }

  for (final refusal in _refusals('/vote/')) {
    testWidgets('09, a change of vote, $refusal: the seal stays on the name '
        'the server has', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_voting_locked'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.answerPost('/vote/', refusal, status: 409);
      final me = _holdMe(s);
      await pressLikeAFinger(tester, voteRow('Ben'));
      await tester.pump(const Duration(milliseconds: 500));
      await pressLikeAFinger(tester, sentButton.last);
      await s.settle(tester);
      String sealed() => tester
          .widgetList<VoteSlip>(find.byType(VoteSlip))
          .singleWhere((row) => row.sealed)
          .name;
      for (var i = 0; i < 30; i++) {
        expect(sealed(), 'Cleo');
        expect(buttonSays('Change to Ben'), isTrue);
        expect(downOf(tester), 1);
        await tester.pump(fingerFrame);
      }
      _meComes(s, me);
      await s.settle(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(sealed(), 'Cleo');
      expect(plaqueOf(tester).phase, ButtonPhase.done);
      await s.close(tester);
    });
  }
}
