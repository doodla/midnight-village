import 'dart:async';
import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';

// A tap the table waits for is not lost while its player's phone is online:
// it goes again by itself until the server has it, its stage is over or the
// player taps something else (`TapSending`, one mechanism for every lane).
// Recorded answers; the line is what the test says it is.

Map<String, dynamic> answerOf(String name) =>
    ContractSamples.map('http/game/$name');

void main() {
  Future<LiveGameSetup> phone(Map<String, dynamic> me) async {
    final setup = LiveGameSetup.create(me);
    addTearDown(setup.dispose);
    await setup.load();
    await setup.settle();
    return setup;
  }

  HeldReplies hold(LiveGameSetup setup, String endpoint) => setup.http.hold(
    method: 'POST',
    path: '/onuw/games/${setup.gameId}/$endpoint/',
  );

  List<Map<String, dynamic>> bodies(LiveGameSetup setup, String endpoint) => [
    for (final r in setup.http.requests)
      if (r.method == 'POST' && r.path.endsWith('/$endpoint/'))
        (r.data as Map).cast<String, dynamic>(),
  ];

  Future<TapOutcome> chooses(LiveGameSetup s, int players) =>
      s.notifier.choose(s.game.me.prompt!.stage, [
        for (final seat
            in s.game.me.seats
                .where((seat) => seat.id != s.game.me.playerId)
                .take(players))
          PlayerPick(seat.id),
      ]);

  /// Every tap a player makes, with the recorded `/me/` of the stage after
  /// it (none for the night's results: they are seen in any stage), at a table waiting for it.
  final taps =
      <
        String,
        ({
          String me,
          String? then,
          String endpoint,
          String answer,
          OutboxLane lane,
          Future<TapOutcome> Function(LiveGameSetup) tap,
        })
      >{
        "the Troublemaker's swap": (
          me: 'me_choose_prompt_troublemaker',
          then: 'me_discussion_choose_troublemaker',
          endpoint: 'action',
          answer: 'choose_submitted_troublemaker',
          lane: OutboxLane.choose,
          tap: (s) => chooses(s, 2),
        ),
        "the Robber's": (
          me: 'me_choose_prompt_robber',
          then: 'me_discussion_choose_robber',
          endpoint: 'action',
          answer: 'choose_submitted_robber',
          lane: OutboxLane.choose,
          tap: (s) => chooses(s, 1),
        ),
        "the Drunk's": (
          me: 'me_choose_prompt_drunk',
          then: 'me_discussion_choose_drunk',
          endpoint: 'action',
          // Told nothing, as the Troublemaker.
          answer: 'choose_submitted_troublemaker',
          lane: OutboxLane.choose,
          tap: (s) =>
              s.notifier.choose(s.game.me.prompt!.stage, const [CenterPick(1)]),
        ),
        "the Doppelganger's copy": (
          me: 'me_choose_prompt_doppelganger_look',
          then: 'me_discussion_choose_doppelganger',
          endpoint: 'action',
          answer: 'choose_submitted_doppelganger_look',
          lane: OutboxLane.choose,
          tap: (s) => chooses(s, 1),
        ),
        'a pick': (
          me: 'me_voting_unpicked',
          then: 'me_results',
          endpoint: 'vote',
          answer: 'vote_picked',
          lane: OutboxLane.vote,
          tap: (s) => s.notifier.pickVote(30),
        ),
        'a given vote': (
          me: 'me_voting_unpicked',
          then: 'me_results',
          endpoint: 'vote',
          answer: 'vote_locked',
          lane: OutboxLane.vote,
          tap: (s) => s.notifier.lockVote(29),
        ),
        'Ready at the look': (
          me: 'me_look_stage',
          then: 'me_choose_prompt_seer',
          endpoint: 'ready',
          answer: 'ready_look',
          lane: OutboxLane.ready,
          tap: (s) => s.notifier.setReady(true),
        ),
        'Ready to vote': (
          me: 'me_discussion_choose_villager',
          then: 'me_voting_unpicked',
          endpoint: 'ready',
          answer: 'ready_talk',
          lane: OutboxLane.ready,
          tap: (s) => s.notifier.setReady(true),
        ),
        'Ready taken back': (
          me: 'me_talk_ready',
          then: 'me_voting_unpicked',
          endpoint: 'ready',
          answer: 'ready_talk_off',
          lane: OutboxLane.ready,
          tap: (s) => s.notifier.setReady(false),
        ),
        'the night results seen': (
          me: 'me_discussion_choose_seer',
          then: null,
          endpoint: 'night-results/seen',
          answer: 'night_results_seen',
          lane: OutboxLane.ack,
          tap: (s) => s.notifier.acknowledgeNightResults(),
        ),
      };

  for (final MapEntry(key: name, value: t) in taps.entries) {
    test('$name, its line gone: sent again at once when the browser is back on '
        'a network, though the first sending and a /me/ hang; the same request; '
        'landed', () async {
      final setup = await phone(recordedMe(t.me));
      setup.answerPost('/${t.endpoint}/', 'game/${t.answer}');
      final posts = hold(setup, t.endpoint);
      setup.http.hold(method: 'GET', path: '/onuw/games/${setup.gameId}/me/');
      final outcome = t.tap(setup);
      await setup.settle();
      expect(posts.length, 1);
      setup.networkBack();
      await setup.settle();
      expect(posts.length, 2);
      final sent = bodies(setup, t.endpoint);
      expect(sent[1], sent[0]);
      expect(setup.game.tapOf(t.lane), TapState.sending);
      posts.release(1);
      expect(await outcome, const Answered(ChooseAnswer.taken));
      expect(setup.game.tapOf(t.lane), isNot(TapState.sending));
      expect(setup.game.tapOf(t.lane), isNot(TapState.lost));
      setup.networkBack();
      await setup.settle();
      expect(setup.posts('/${t.endpoint}/'), 2, reason: 'the server has it');
    });

    test('$name, no sign and no answer: it goes again on the backoff, "lost" '
        'only once that failed too, and lands with nobody tapping', () async {
      final setup = await phone(recordedMe(t.me));
      setup.failPost('/${t.endpoint}/');
      expect(await t.tap(setup), const Answered(ChooseAnswer.notSent));
      expect(setup.posts('/${t.endpoint}/'), greaterThanOrEqualTo(2));
      expect(setup.game.tapOf(t.lane), TapState.lost);
      setup.answerPost('/${t.endpoint}/', 'game/${t.answer}');
      await setup.wait(testHealTiming.maxRetry * 2);
      expect(setup.game.tapOf(t.lane), isNot(TapState.lost));
      expect(setup.game.tapOf(t.lane), isNot(TapState.sending));
      final sent = bodies(setup, t.endpoint);
      expect(sent, everyElement(equals(sent.first)));
    });
  }

  for (final MapEntry(key: name, value: t) in taps.entries) {
    final then = t.then;
    if (then == null) continue;
    test('$name, lost, and its stage over before the line is back: never sent '
        'into the next', () async {
      final setup = await phone(recordedMe(t.me));
      setup.failPost('/${t.endpoint}/');
      await t.tap(setup);
      setup
        ..answerMe(
          withValues(recordedMe(then), {
            'game_id': setup.gameId,
            'player_id': setup.game.server.playerId,
          }),
        )
        ..answerResults()
        ..answerPost('/${t.endpoint}/', 'game/${t.answer}');
      final was = setup.game.server.stage;
      await setup.notifier.refresh();
      expect(setup.game.server.stage, isNot(was));
      // A copy that left just before the stage was read is on its way still.
      await setup.settle();
      final sent = setup.posts('/${t.endpoint}/');
      setup.networkBack();
      await setup.wait(testHealTiming.maxRetry * 3);
      expect(setup.posts('/${t.endpoint}/'), sent);
      expect(setup.game.tapOf(t.lane), TapState.none);
    });
  }

  test("the Doppelganger's copy lands by itself: her new turn is offered, and "
      'chosen in as any other', () async {
    final setup = await phone(recordedMe('me_choose_prompt_doppelganger_look'));
    setup.failPost('/action/');
    await chooses(setup, 1);
    expect(setup.game.tapOf(OutboxLane.choose), TapState.lost);
    // The server offers the turn once it has the copy.
    setup.http.answerEach(
      method: 'POST',
      path: '/onuw/games/${setup.gameId}/action/',
      answer: (_) => setup
        ..answerMe(recordedMe('me_choose_doppelganger_followup'))
        ..answerPost('/action/', 'game/choose_submitted_doppelganger_look'),
    );
    setup.networkBack();
    await setup.wait(testHealTiming.maxRetry * 3);
    final copies = bodies(setup, 'action');
    expect(copies, everyElement(equals(copies.first)));
    expect(setup.game.tapOf(OutboxLane.choose), TapState.none);
    final turn = setup.game.me.prompt!;
    expect((turn.used, turn.chosen), (false, 1));
    setup.answerPost('/action/', 'game/choose_submitted_doppelganger_followup');
    expect(await chooses(setup, 1), const Answered(ChooseAnswer.taken));
    expect(bodies(setup, 'action').last['chosen'], 1);
    expect(bodies(setup, 'action'), hasLength(copies.length + 1));
  });

  test(
    'a /me/ that shows the lost tap stored: landed, not sent again',
    () async {
      final setup = await phone(recordedMe('me_voting_unpicked'));
      setup.failPost('/vote/');
      await setup.notifier.lockVote(29);
      expect(setup.game.tapOf(OutboxLane.vote), TapState.lost);
      setup.answerMe(
        withValues(recordedMe('me_voting_unpicked'), {
          'my_vote': {'target_player_id': 29, 'locked': true},
        }),
      );
      await setup.notifier.refresh();
      await setup.settle();
      final sent = setup.posts('/vote/');
      await setup.wait(testHealTiming.maxRetry * 2);
      expect(setup.posts('/vote/'), sent);
      expect(setup.game.settledMe.myVote, MyVote.local(29, locked: true));
    },
  );

  group('a newer tap', () {
    for (final heard in [false, true]) {
      test(
        'heard server: $heard. A lock leaves immediately without repeating the pick, '
        'then once more while both answers hang',
        () {
          fakeAsync((time) {
            const timing = HealTiming();
            final setup = LiveGameSetup.create(
              recordedMe('me_voting_unpicked'),
              timing: timing,
            );
            unawaited(setup.load());
            time.elapse(const Duration(seconds: 1));
            final posts = hold(setup, 'vote');
            setup.answerPost('/vote/', 'game/vote_picked');
            unawaited(setup.notifier.pickVote(30));
            time.elapse(Duration.zero);
            final picked = setup.game;
            expect(picked.me, same(picked.me));
            expect(picked.settledMe.myVote, isNull);
            setup.answerPost('/vote/', 'game/vote_locked');
            unawaited(setup.notifier.lockVote(29));
            time.elapse(Duration.zero);
            expect(posts.length, 2);
            expect(picked.me.myVote, MyVote.local(30, locked: false));
            expect(setup.game.me.myVote, MyVote.local(29, locked: true));
            expect(setup.game.settledMe.myVote, isNull);

            // Only the lock can repeat, even after hearing the server.
            if (heard) {
              unawaited(setup.notifier.refresh());
              time.elapse(Duration.zero);
            }
            final sent = bodies(setup, 'vote');
            expect(sent, hasLength(2));
            expect(sent.last['lock'], isTrue);
            expect(sent.last['target_player_id'], 29);
            expect(sent.last['asked'], greaterThan(sent.first['asked'] as int));
            const tick = Duration(milliseconds: 1);
            time.elapse(timing.doubtAfter - tick);
            expect(posts.length, 2);
            time.elapse(tick);
            expect(posts.length, 3);
            expect(bodies(setup, 'vote').last, sent.last);
            time.elapse(timing.doubtAfter * 2);
            expect(posts.length, 3, reason: 'only one extra copy');

            posts.release(2);
            time.elapse(Duration.zero);
            expect(setup.game.tapOf(OutboxLane.vote), TapState.landed);
            posts.releaseAll();
            time.elapse(timing.lostAfter);
            expect(setup.game.settledMe.myVote, MyVote.local(29, locked: true));
            expect(setup.posts('/vote/'), 3);
            setup.dispose();
          });
        },
      );
    }

    test('a pick without an answer does not hold the vote given behind it: '
        'even without a network event', () async {
      final setup = await phone(recordedMe('me_voting_unpicked'));
      setup.answerPost('/vote/', 'game/vote_locked');
      final posts = hold(setup, 'vote');
      final pick = setup.notifier.pickVote(29);
      await setup.settle();
      unawaited(setup.notifier.lockVote(29));
      await setup.settle();
      final sent = bodies(setup, 'vote');
      expect(sent, hasLength(2));
      expect(sent[1]['lock'], isTrue);
      expect(sent[1]['asked'], greaterThan(sent[0]['asked'] as int));
      posts.release(1);
      await setup.settle();
      expect(setup.game.tapOf(OutboxLane.vote), TapState.landed);
      expect(setup.game.settledMe.myVote, MyVote.local(29, locked: true));
      posts.lose();
      expect(await pick, const Answered(ChooseAnswer.notSent));
      await setup.wait(testHealTiming.maxRetry * 2);
      expect(setup.posts('/vote/'), 2, reason: 'the pick never goes again');
      expect(setup.game.me.myVote, MyVote.local(29, locked: true));
    });

    test('the pick is lost, and the vote given behind it goes onto the same '
        'dead line and is lost too: the vote itself goes again', () async {
      final setup = await phone(recordedMe('me_voting_unpicked'));
      setup.answerPost('/vote/', 'game/vote_locked');
      final posts = hold(setup, 'vote');
      unawaited(setup.notifier.pickVote(29));
      await setup.settle();
      unawaited(setup.notifier.lockVote(29));
      posts.lose();
      await setup.settle();
      expect([for (final b in bodies(setup, 'vote')) b['lock']], [false, true]);
      setup.networkBack();
      await setup.settle();
      final sent = bodies(setup, 'vote');
      expect(sent, hasLength(3));
      expect(sent[2], sent[1]);
      posts.release(1);
      await setup.settle();
      expect(setup.game.tapOf(OutboxLane.vote), TapState.landed);
      expect(setup.game.settledMe.myVote, MyVote.local(29, locked: true));
    });

    test('a newer pick: the lost one before it never goes again', () async {
      final setup = await phone(recordedMe('me_voting_unpicked'));
      setup.failPost('/vote/');
      await setup.notifier.pickVote(29);
      final older = setup.posts('/vote/');
      setup.answerPost('/vote/', 'game/vote_picked');
      await setup.notifier.pickVote(30);
      setup.networkBack();
      await setup.wait(testHealTiming.maxRetry * 3);
      final after = bodies(setup, 'vote').sublist(older);
      expect([for (final b in after) b['target_player_id']], [30]);
    });

    test('the opposite Ready takes the place of a lost one', () async {
      final setup = await phone(recordedMe('me_discussion_choose_villager'));
      setup.failPost('/ready/');
      await setup.notifier.setReady(true);
      setup.answerPost('/ready/', 'game/ready_talk_off');
      expect(
        await setup.notifier.setReady(false),
        const Answered(ChooseAnswer.taken),
      );
      final sent = bodies(setup, 'ready').length;
      expect(bodies(setup, 'ready').last['ready'], isFalse);
      await setup.wait(testHealTiming.maxRetry * 2);
      expect(bodies(setup, 'ready'), hasLength(sent));
      expect(setup.game.me.ready, isFalse);
    });

    test('the same Ready once it is lost is its "Try again"', () async {
      final setup = await phone(recordedMe('me_discussion_choose_villager'));
      setup.failPost('/ready/');
      await setup.notifier.setReady(true);
      final posts = hold(setup, 'ready');
      final before = setup.posts('/ready/');
      setup.answerPost('/ready/', 'game/ready_talk');
      final again = setup.notifier.setReady(true);
      expect(setup.game.tapOf(OutboxLane.ready), TapState.sending);
      await setup.settle();
      expect(setup.posts('/ready/'), before + 1);
      posts.releaseAll();
      expect(await again, const Answered(ChooseAnswer.taken));
    });

    test('over one that is answered but not read yet: the older one still '
        'shows as settled, never the server from before both', () async {
      final setup = await phone(recordedMe('me_voting_unpicked'));
      setup.answerPost('/vote/', 'game/vote_picked');
      await setup.notifier.pickVote(30);
      final posts = hold(setup, 'vote');
      setup.http.hold(method: 'GET', path: '/onuw/games/${setup.gameId}/me/');
      setup.http.answer(
        'POST',
        '/onuw/games/${setup.gameId}/vote/',
        {'detail': 'no', 'code': 'bad_request'},
        status: 400,
        offContract: true,
      );
      final next = setup.notifier.pickVote(28);
      expect(setup.game.settledMe.myVote, MyVote.local(30, locked: false));
      expect(setup.game.me.myVote, MyVote.local(28, locked: false));
      await setup.settle();
      posts.releaseAll();
      expect(await next, const Answered(ChooseAnswer.refused));
      expect(setup.game.me.myVote, MyVote.local(30, locked: false));
    });

    test('its tap time is above the one before it, though the phone clock '
        'stands still', () async {
      final setup = await phone(recordedMe('me_voting_unpicked'));
      setup.answerPost('/vote/', 'game/vote_picked');
      for (final seat in [28, 29, 30]) {
        await setup.notifier.pickVote(seat);
      }
      final asked = [for (final b in bodies(setup, 'vote')) b['asked'] as int];
      expect(asked, [...asked]..sort());
      expect(asked.toSet(), hasLength(3));
    });
  });

  test('the server holds a newer tap time (another phone of this player, its '
      'clock ahead): the tap goes once more above it', () async {
    final setup = await phone(recordedMe('me_voting_unpicked'));
    final path = '/onuw/games/${setup.gameId}/vote/';
    int? newest;
    setup.http.answerEach(
      method: 'POST',
      path: path,
      answer: (request) {
        if (newest != null) {
          setup.answerPost('/vote/', 'game/vote_picked');
          return;
        }
        final asked = (request.data as Map)['asked'] as int;
        setup.http.answer(
          'POST',
          path,
          withValues(answerOf('vote_stale'), {'newest': newest = asked + 5000}),
          status: 409,
        );
      },
    );
    expect(
      await setup.notifier.pickVote(30),
      const Answered(ChooseAnswer.taken),
    );
    final sent = bodies(setup, 'vote');
    expect(sent, hasLength(2));
    expect(sent[1]['asked'], greaterThan(newest!));
    // The next tap is above that one.
    await setup.notifier.pickVote(28);
    expect(
      bodies(setup, 'vote').last['asked'],
      greaterThan(sent[1]['asked'] as int),
    );
  });

  for (final raised in ['answered', 'lost']) {
    test('two copies out when the server holds a newer tap time, the one '
        'raised above it is $raised: the other\'s stale answer does not end '
        'the tap', () async {
      final setup = await phone(recordedMe('me_voting_untimed'));
      final path = '/onuw/games/${setup.gameId}/vote/';
      final target = setup.game.server.seats.last.id;
      final newest = sampleClockStart.millisecondsSinceEpoch + 600000;
      setup.http.answerEach(
        method: 'POST',
        path: path,
        answer: (request) {
          final late = ((request.data as Map)['asked'] as int) < newest;
          setup.http.answer(
            'POST',
            path,
            late
                ? withValues(answerOf('vote_stale'), {'newest': newest})
                : withValues(answerOf('vote_locked'), {
                    'target_player_id': target,
                  }),
            status: late ? 409 : 200,
          );
        },
      );
      final posts = hold(setup, 'vote');
      unawaited(setup.notifier.lockVote(target));
      await setup.settle();
      setup.networkBack();
      await setup.settle();
      expect(posts.length, 2);

      posts.release();
      await setup.settle();
      expect(bodies(setup, 'vote').last['asked'], greaterThan(newest));
      posts.release();
      await setup.settle();
      expect(setup.game.tapOf(OutboxLane.vote), isNot(TapState.none));

      setup.http.stopHolding(method: 'POST', path: path);
      if (raised == 'lost') posts.lose();
      posts.releaseAll();
      await setup.wait(testHealTiming.maxRetry * 3);
      expect(setup.game.tapOf(OutboxLane.vote), TapState.landed);
      expect(setup.game.me.myVote, MyVote.local(target, locked: true));
    });
  }

  test('another player signs in on this phone while a tap is lost: it is '
      'never sent as them', () async {
    final setup = await phone(recordedMe('me_voting_untimed'));
    setup.failPost('/vote/');
    await setup.notifier.lockVote(setup.game.server.seats.last.id);
    expect(setup.game.tapOf(OutboxLane.vote), TapState.lost);

    setup.signIn(null);
    await setup.settle();
    final sent = setup.posts('/vote/');
    await setup.wait(testHealTiming.maxRetry * 3);
    setup
      ..signIn(999)
      ..networkBack()
      ..reconnect();
    await setup.wait(testHealTiming.maxRetry * 3);
    expect(setup.posts('/vote/'), sent);
  });

  group('a table that no clock ends', () {
    test('the vote: the last given vote is lost, the line comes back, nobody '
        'taps: it lands and the game ends', () async {
      final setup = await phone(recordedMe('me_voting_untimed'));
      expect(setup.game.server.deadline, isNull);
      final target = setup.game.server.seats
          .firstWhere((s) => s.id != setup.game.server.playerId)
          .id;
      setup.failPost('/vote/');
      expect(
        await setup.notifier.lockVote(target),
        const Answered(ChooseAnswer.notSent),
      );
      final path = '/onuw/games/${setup.gameId}/vote/';
      // The server reveals when it has the vote, and only then.
      setup.http.answerEach(
        method: 'POST',
        path: path,
        answer: (_) {
          setup
            ..answerMe(
              withValues(recordedMe('me_results'), {'game_id': setup.gameId}),
            )
            ..answerResults();
          setup.http.answer(
            'POST',
            path,
            withValues(answerOf('vote_locked'), {'target_player_id': target}),
          );
        },
      );
      // The phone is back: the vote goes, then the socket opens and reads.
      setup.networkBack();
      await setup.settle();
      setup.reconnect();
      await setup.wait(testHealTiming.maxRetry * 3);
      expect(setup.game.server.phase, GamePhase.results);
    });

    test('the vote, its line dead for five minutes and nothing said of its '
        'return: sent again all along, always shown as not landed, and in '
        'within the longest wait of the line being back', () {
      fakeAsync((async) {
        const timing = HealTiming();
        final setup = LiveGameSetup.create(
          recordedMe('me_voting_untimed'),
          timing: timing,
        );
        unawaited(setup.load());
        async.elapse(const Duration(seconds: 1));
        final target = setup.game.server.seats
            .firstWhere((s) => s.id != setup.game.server.playerId)
            .id;
        setup.failGet('/onuw/games/${setup.gameId}/me/');
        setup.http.answer(
          'POST',
          '/onuw/games/${setup.gameId}/vote/',
          withValues(answerOf('vote_locked'), {'target_player_id': target}),
        );
        // Each sending hangs as long as a request waits, then fails.
        final posts = hold(setup, 'vote');
        unawaited(setup.notifier.lockVote(target));
        final shown = <TapState>{};
        var (sent, quiet, longest) = (0, 0, 0);
        for (var second = 0; second < 300; second++) {
          async.elapse(const Duration(seconds: 1));
          shown.add(setup.game.tapOf(OutboxLane.vote));
          if (second % 10 == 9 && posts.length > 0) posts.lose();
          final now = setup.posts('/vote/');
          quiet = now == sent ? quiet + 1 : 0;
          longest = math.max(longest, quiet);
          sent = now;
        }
        expect(shown, {TapState.sending, TapState.lost});
        expect(longest, lessThanOrEqualTo(21));
        setup.http.stopHolding(
          method: 'POST',
          path: '/onuw/games/${setup.gameId}/vote/',
        );
        while (posts.length > 0) {
          posts.lose();
        }
        async.elapse(timing.maxRetry);
        expect(setup.posts('/vote/'), sent + 1);
        expect(setup.game.tapOf(OutboxLane.vote), TapState.landed);
        setup.dispose();
        async.elapse(const Duration(minutes: 1));
      });
    });

    test('the talk: the last Ready is lost, the line comes back, nobody taps: '
        'it lands', () async {
      final setup = await phone(recordedMe('me_talk_untimed'));
      expect(setup.game.server.deadline, isNull);
      setup.failPost('/ready/');
      await setup.notifier.setReady(true);
      expect(setup.game.tapOf(OutboxLane.ready), TapState.lost);
      setup.answerPost('/ready/', 'game/ready_talk');
      setup.networkBack();
      await setup.settle();
      expect(setup.game.tapOf(OutboxLane.ready), TapState.landed);
    });
  });

  test('an event from the server says the line is up: a failed tap goes again '
      'without waiting for the backoff', () async {
    final setup = LiveGameSetup.create(
      recordedMe('me_discussion_choose_villager'),
      timing: const HealTiming(doubtAfter: Duration.zero),
    );
    addTearDown(setup.dispose);
    await setup.load();
    await setup.settle();
    final posts = hold(setup, 'ready');
    setup.answerPost('/ready/', 'game/ready_talk');
    final tap = setup.notifier.setReady(true);
    await setup.settle();
    posts.lose();
    await setup.settle();
    expect(setup.posts('/ready/'), 1);
    setup.ws.addServerEvent(ContractSamples.map('ws/game/progress_talk'));
    await setup.settle();
    expect(setup.posts('/ready/'), 2);
    posts.releaseAll();
    expect(await tap, const Answered(ChooseAnswer.taken));
  });

  test('a table that is closed: nothing is sent any more', () async {
    final setup = await phone(recordedMe('me_discussion_choose_villager'));
    setup.failPost('/ready/');
    await setup.notifier.setReady(true);
    setup.http.answer(
      'GET',
      '/onuw/games/${setup.gameId}/me/',
      answerOf('me_not_found'),
      status: 404,
    );
    await setup.notifier.refresh();
    await setup.settle();
    final sent = setup.posts('/ready/');
    setup.networkBack();
    await setup.wait(testHealTiming.maxRetry * 3);
    expect(setup.posts('/ready/'), sent);
  });

  test('no longer in the game (403): refused as before, nothing sent '
      'again', () async {
    final setup = await phone(recordedMe('me_voting_unpicked'));
    setup.answerPost('/vote/', 'game/vote_not_a_player', status: 403);
    expect(
      await setup.notifier.lockVote(29),
      const Answered(ChooseAnswer.refused),
    );
    setup.networkBack();
    await setup.wait(testHealTiming.maxRetry * 3);
    expect(setup.posts('/vote/'), 1);
    expect(setup.game.me.myVote, isNull);
  });

  test('Ready taken back while its sending hangs, and the server heard from '
      'since: the newer tap goes next, not the old one again', () {
    fakeAsync((time) {
      const timing = HealTiming();
      final setup = LiveGameSetup.create(
        ContractSamples.map('http/game/me_discussion_choose_villager'),
        timing: timing,
      );
      unawaited(setup.load());
      time.elapse(const Duration(seconds: 1));
      final sends = hold(setup, 'ready');
      setup.answerPost('/ready/', 'game/ready_talk');
      List<Object?> sent() => [
        for (final body in bodies(setup, 'ready')) body['ready'],
      ];
      unawaited(setup.notifier.setReady(true));
      time.elapse(Duration.zero);
      unawaited(setup.notifier.setReady(false));
      setup.ws.addServerEvent(GameEvents.beat());
      time.elapse(timing.doubtAfter - const Duration(milliseconds: 1));
      expect(sent(), [true]);
      time.elapse(const Duration(milliseconds: 1));
      expect(sent(), [true, false]);
      sends.releaseAll();
      setup.dispose();
    });
  });
}
