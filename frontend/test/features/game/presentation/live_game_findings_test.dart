// The paths a model of the phone found (docs/dev/models/), each replayed
// against the real notifier from recorded payloads. Each test states the
// rule it holds the app to.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/from_sample.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/live_game_setup.dart';

/// [me] with its prompt's values changed: a state the recorder has no
/// sample of, reached by changing values only.
Map<String, dynamic> withPrompt(
  Map<String, dynamic> me,
  Map<String, dynamic> values,
) => withValues(me, {
  'action_prompt': withValues(
    (me['action_prompt'] as Map).cast<String, dynamic>(),
    values,
  ),
});

void main() {
  Future<LiveGameSetup> phone(Map<String, dynamic> body) async {
    final setup = LiveGameSetup.create(body);
    addTearDown(setup.dispose);
    await setup.load();
    await setup.settle();
    return setup;
  }

  String mePath(LiveGameSetup setup) => '/onuw/games/${setup.gameId}/me/';

  group('a fetch the screen depends on is made again until it succeeds', () {
    test('F1: the fetch after a taken choose fails: it is retried, and her '
        'follow-up arms while window 1 is open', () {
      // Time moves only when told to: however busy the machine, the retry
      // cannot come before the fetches are counted.
      fakeAsync((async) {
        final look = recordedMe('me_choose_prompt_doppelganger_look');
        final setup = LiveGameSetup.create(look);
        addTearDown(setup.dispose);
        unawaited(setup.load());
        async.elapse(Duration.zero);
        setup.answerPost('/action/', 'game/choose_submitted_doppelganger_look');
        setup.failGet(mePath(setup)); // the fetch after the 200: no answer
        final stage = setup.game.me.stage!;
        TapOutcome? answer;
        unawaited(
          setup.notifier
              .choose(stage, const [PlayerPick(33)])
              .then((outcome) => answer = outcome),
        );
        async.elapse(Duration.zero);
        expect(answer?.forBoard, ChooseAnswer.taken);
        const lastMs = Duration(milliseconds: 1);
        async.elapse(testHealTiming.firstRetry - lastMs);
        expect(
          setup.meFetches,
          2,
          reason: 'the one fetch after a taken choose',
        );
        expect(setup.game.me.prompt!.turn, 0, reason: 'not read yet');
        // The network is back. No event comes, the deadline is far away.
        setup.answerMe(recordedMe('me_choose_doppelganger_followup'));
        async.elapse(lastMs);
        expect(setup.meFetches, 3, reason: 'the retry, once');
        expect(setup.game.me.prompt!.turn, 1, reason: 'her follow-up turn');
        expect(setup.game.me.prompt!.used, isFalse);
      });
    });

    test('F3: Riverpod does not rebuild the game behind its back: a tap in '
        'flight survives a first /me/ that failed', () async {
      final look = recordedMe('me_choose_prompt_doppelganger_look');
      final setup = LiveGameSetup.create(look);
      addTearDown(setup.dispose);
      setup.failGet(mePath(setup));
      setup.container.listen(liveGameProvider(setup.gameId), (_, _) {});
      await setup.settle();
      setup.answerMe(look); // the notifier's own retry loads it
      await setup.until(
        () => setup.container.read(liveGameProvider(setup.gameId)).hasValue,
      );
      expect(
        setup.container.read(liveGameProvider(setup.gameId)).value != null,
        isTrue,
      );
      setup.answerPost('/action/', 'game/choose_submitted_doppelganger_look');
      final posts = setup.http.hold(
        method: 'POST',
        path: '/onuw/games/${setup.gameId}/action/',
      );
      final first = setup.notifier.choose(setup.game.me.stage!, const [
        PlayerPick(33),
      ]);
      // Long past when Riverpod's default retry of the failed build fires.
      await setup.wait(const Duration(milliseconds: 300));
      expect(setup.game.outbox.current(OutboxLane.choose), isNotNull);
      setup.answerMe(recordedMe('me_choose_doppelganger_followup'));
      posts.releaseAll();
      expect((await first).forBoard, ChooseAnswer.taken);
      await setup.until(() => setup.game.me.prompt?.turn == 1);
      expect(setup.game.me.prompt!.turn, 1, reason: 'follow-up armed');
      expect(setup.posts('/action/'), 1);
    });

    test('the socket is back while failed results wait for their next try: '
        'read now, once', () async {
      final setup = LiveGameSetup.create(
        recordedMe('me_results'),
        timing: const HealTiming(firstRetry: Duration(minutes: 1)),
      );
      addTearDown(setup.dispose);
      final results = '/onuw/games/${setup.gameId}/results/';
      setup.failGet(results);
      await setup.load();
      await setup.settle();
      expect(setup.game.outcomeFailing, isTrue);

      setup.answerResults();
      setup.reconnect();
      await setup.settle();
      expect(setup.game.outcome, isNotNull);
      expect(setup.http.requests.where((r) => r.path == results), hasLength(2));
    });

    test('the socket is back at the end board: the results held are read '
        'again, whenever a read of the game that was out lands', () async {
      for (var turns = 0; turns < 6; turns++) {
        final setup = await phone(recordedMe('me_results'));
        final results = '/onuw/games/${setup.gameId}/results/';
        int reads() =>
            setup.http.requests.where((r) => r.path == results).length;
        expect(setup.game.outcome, isNotNull);
        final before = reads();
        unawaited(setup.notifier.refresh());
        for (var i = 0; i < turns; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        setup.reconnect();
        await setup.settle();
        expect(reads(), before + 1, reason: 'back after $turns turns');
      }
    });

    test('F5: at the results a failed GET results/ is fetched again, with no '
        'deadline and no event', () async {
      final setup = LiveGameSetup.create(recordedMe('me_results'));
      addTearDown(setup.dispose);
      setup.failGet('/onuw/games/${setup.gameId}/results/');
      await setup.load();
      await setup.settle();
      expect(setup.game.outcome, isNull);
      setup.answerResults();
      await setup.until(() => setup.game.outcome != null);
      expect(setup.game.outcome, isNotNull);
    });

    test('F6: at the results, a play again whose event was lost: the slow '
        'poll of /me/table/ reaches 02', () async {
      final me = recordedMe('me_results');
      final setup = await phone(me);
      expect(setup.screen!.screen, AppScreen.end);
      // The host plays again: the table waits. The event never arrives.
      setup.answerTable(
        serverMyTable(
          code: me['lobby_code'] as String,
          status: 'waiting',
          gameId: me['game_id'] as String,
          phase: 'results',
        ),
      );
      await setup.wait(const Duration(milliseconds: 200));
      expect(setup.screen!.screen, AppScreen.table);
    });

    test('a cold start with no network: /me/table/ is fetched until it '
        'answers', () async {
      final setup = LiveGameSetup.create(recordedMe('me_talk_ready'));
      addTearDown(setup.dispose);
      setup.failGet('/me/table/');
      expect(setup.screen, isNull, reason: 'nothing to show yet');
      await setup.wait(const Duration(milliseconds: 700));
      setup.answerTable(tableOf(recordedMe('me_talk_ready')));
      await setup.wait(const Duration(seconds: 2));
      expect(setup.screen!.screen, AppScreen.talk);
    });
  });

  group('the turn is what the server says, not what kind suggests', () {
    test('F2: a Doppelganger who copied the Minion has a follow-up turn '
        '(chooses_left 1): not "Chosen"', () {
      final minion = withPrompt(recordedMe('me_choose_doppelganger_followup'), {
        'kind': 'none',
        'shapes': [
          {'any': 1},
        ],
        'role_acting_as': 'Minion',
      });
      final prompt = FromSample.gameMe(minion).prompt!;
      expect(prompt.chosen, 1);
      expect(prompt.choosesLeft, 1);
      expect(prompt.used, isFalse);
      expect(prompt.turn, 1, reason: 'a new turn: the board arms again');
    });

    test(
      'after a taken choose, /me/ decides: still one left is armed again',
      () async {
        // A choose from a stale prompt is answered 200 and stored nowhere:
        // its answer says one is still left (a resend's answer carries the
        // server's own `chooses_left`), so the phone reads /me/, which arms it.
        final seer = recordedMe('me_choose_prompt_seer');
        final setup = await phone(seer);
        setup.answerPost('/action/', 'game/choose_resent_doppelganger_look');
        setup.answerMe(seer); // the server still has chosen 0, one left
        await setup.notifier.choose(setup.game.me.stage!, const [SelfPick()]);
        await setup.settle();
        expect(setup.game.me.prompt!.used, isFalse);
      },
    );

    test('F4: every choose carries the prompt\'s chosen', () async {
      final setup = await phone(recordedMe('me_choose_doppelganger_followup'));
      setup.answerPost('/action/', 'game/choose_submitted_window1_second');
      await setup.notifier.choose(setup.game.me.stage!, const [
        CenterPick(0),
        CenterPick(2),
      ]);
      expect(setup.lastBody('/action/'), {
        'action_type': 'choose',
        'picks': [
          {'center_index': 0},
          {'center_index': 2},
        ],
        'stage': setup.game.me.stage,
        'chosen': 1,
      });
    });
  });

  group('the results ack', () {
    test('a lost ack is sent again by itself, without "Try again"', () async {
      final setup = await phone(recordedMe('me_talk_ready'));
      setup.failPost('/night-results/seen/');
      await setup.notifier.acknowledgeNightResults();
      expect(setup.game.unsent, isEmpty, reason: 'nothing for the player');
      // The server never got it (its /me/ still says 0 seen): sent again.
      setup.answerPost('/night-results/seen/', 'game/night_results_seen');
      await setup.wait(const Duration(milliseconds: 100));
      expect(setup.posts('/night-results/seen/'), greaterThanOrEqualTo(2));
      expect(setup.lastBody('/night-results/seen/'), {'seen': 1});
    });

    test('after a restart, /me/ says it was sent: not sent again', () async {
      final setup = await phone(
        withValues(recordedMe('me_talk_ready'), {'night_results_seen': 1}),
      );
      expect(await setup.notifier.acknowledgeNightResults(), isA<Declined>());
      expect(setup.posts('/night-results/seen/'), 0);
    });
  });

  test('a game answered 404 then found again is no longer closed', () async {
    final setup = await phone(recordedMe('me_talk_ready'));
    setup.http.answer(
      'GET',
      mePath(setup),
      ContractSamples.load('http/game/me_not_found'),
      status: 404,
    );
    await setup.notifier.refresh();
    expect(setup.game.tableClosed, isTrue);
    setup.answerMe(recordedMe('me_talk_ready'));
    await setup.notifier.refresh();
    expect(setup.game.tableClosed, isFalse);
  });
}
