import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/perf/perf.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';

// What the phone counts of its lost taps: one loss a tap, when the player is
// told, and one landing if the server has it in the end. The game's real
// sending, recorded answers, and a recorder that writes down what it is told.

final class _Written implements PerfRecorder {
  final said = <String>[];

  @override
  bool get on => true;

  @override
  void tapLost(PlayerTap kind) => said.add('lost ${kind.name}');

  @override
  void tapLanded(PlayerTap kind) => said.add('landed ${kind.name}');

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

final class _Throwing extends _Written {
  @override
  void tapLost(PlayerTap kind) {
    super.tapLost(kind);
    throw StateError('lost');
  }

  @override
  void tapLanded(PlayerTap kind) {
    super.tapLanded(kind);
    throw StateError('landed');
  }
}

typedef _Tap = ({
  String me,
  String endpoint,
  String answer,
  OutboxLane lane,
  Future<TapOutcome> Function(LiveGameSetup) tap,
});

Future<TapOutcome> _chooses(LiveGameSetup s, int players) =>
    s.notifier.choose(s.game.me.prompt!.stage, [
      for (final seat
          in s.game.me.seats
              .where((seat) => seat.id != s.game.me.playerId)
              .take(players))
        PlayerPick(seat.id),
    ]);

final _taps = <PlayerTap, _Tap>{
  PlayerTap.choose: (
    me: 'me_choose_prompt_robber',
    endpoint: '/action/',
    answer: 'choose_submitted_robber',
    lane: OutboxLane.choose,
    tap: (s) => _chooses(s, 1),
  ),
  PlayerTap.vote: (
    me: 'me_voting_unpicked',
    endpoint: '/vote/',
    answer: 'vote_locked',
    lane: OutboxLane.vote,
    tap: (s) => s.notifier.lockVote(29),
  ),
  PlayerTap.ready: (
    me: 'me_discussion_choose_villager',
    endpoint: '/ready/',
    answer: 'ready_talk',
    lane: OutboxLane.ready,
    tap: (s) => s.notifier.setReady(true),
  ),
  PlayerTap.ack: (
    me: 'me_discussion_choose_seer',
    endpoint: '/night-results/seen/',
    answer: 'night_results_seen',
    lane: OutboxLane.ack,
    tap: (s) => s.notifier.acknowledgeNightResults(),
  ),
};

void main() {
  late _Written recorder;

  void record(_Written with_) {
    Perf.recorder = recorder = with_;
    addTearDown(() => Perf.recorder = const PerfOff());
  }

  setUp(() => record(_Written()));

  Future<LiveGameSetup> phone(String me) async {
    final setup = LiveGameSetup.create(recordedMe(me));
    addTearDown(setup.dispose);
    await setup.load();
    await setup.settle();
    return setup;
  }

  /// A phone whose [t] has been told lost.
  Future<LiveGameSetup> lost(_Tap t) async {
    final setup = await phone(t.me);
    setup.failPost(t.endpoint);
    expect(await t.tap(setup), const Answered(ChooseAnswer.notSent));
    expect(setup.game.tapOf(t.lane), TapState.lost);
    return setup;
  }

  /// The line comes back, and time enough passes for more than one sending.
  Future<void> online(LiveGameSetup setup) async {
    setup.networkBack();
    await setup.wait(testHealTiming.maxRetry * 3);
  }

  HeldReplies hold(LiveGameSetup setup, String endpoint) => setup.http.hold(
    method: 'POST',
    path: '/onuw/games/${setup.gameId}$endpoint',
  );

  for (final MapEntry(key: kind, value: t) in _taps.entries) {
    test('${kind.name}: one loss when it is lost, none more however often it '
        'is tried, one landing when the server has it', () async {
      final setup = await lost(t);
      expect(recorder.said, ['lost ${kind.name}']);
      final sent = setup.posts(t.endpoint);
      await online(setup);
      await online(setup);
      expect(setup.posts(t.endpoint), greaterThan(sent + 1));
      expect(setup.game.tapOf(t.lane), TapState.lost);
      expect(recorder.said, ['lost ${kind.name}']);

      setup.answerPost(t.endpoint, 'game/${t.answer}');
      await online(setup);
      expect(setup.game.tapOf(t.lane), isNot(TapState.lost));
      expect(recorder.said, ['lost ${kind.name}', 'landed ${kind.name}']);
      await online(setup);
      expect(recorder.said, hasLength(2));
    });

    test(
      '${kind.name}: sent again before anyone was told is neither',
      () async {
        final setup = await phone(t.me);
        setup.answerPost(t.endpoint, 'game/${t.answer}');
        final posts = hold(setup, t.endpoint);
        final outcome = t.tap(setup);
        await setup.settle();
        setup.networkBack();
        await setup.settle();
        expect(posts.length, 2);
        posts.releaseAll();
        expect(await outcome, const Answered(ChooseAnswer.taken));
        await setup.settle();
        expect(recorder.said, isEmpty);
      },
    );

    test('${kind.name}: a refusal is not a landing', () async {
      final setup = await lost(t);
      setup.http.answer(
        'POST',
        '/onuw/games/${setup.gameId}${t.endpoint}',
        {'detail': 'no', 'code': 'bad_request'},
        status: 400,
        offContract: true,
      );
      await online(setup);
      expect(setup.game.tapOf(t.lane), TapState.none);
      expect(recorder.said, ['lost ${kind.name}']);
    });

    if (kind == PlayerTap.ack) continue;

    test('${kind.name}: "Try again" is the same tap, lost again or '
        'landed', () async {
      final setup = await lost(t);
      expect(await t.tap(setup), const Answered(ChooseAnswer.notSent));
      expect(
        await setup.notifier.retry(t.lane),
        const Answered(ChooseAnswer.notSent),
      );
      expect(recorder.said, ['lost ${kind.name}']);
      setup.answerPost(t.endpoint, 'game/${t.answer}');
      expect(await t.tap(setup), const Answered(ChooseAnswer.taken));
      await setup.settle();
      expect(recorder.said, ['lost ${kind.name}', 'landed ${kind.name}']);
    });
  }

  test('the ack of a player with no night results is not counted: any read '
      'would show it stored', () async {
    final setup = await phone('me_discussion_choose_villager');
    setup.failPost('/night-results/seen/');
    await setup.notifier.acknowledgeNightResults();
    expect(setup.lastBody('/night-results/seen/'), {'seen': 0});
    expect(setup.game.tapOf(OutboxLane.ack), TapState.lost);
    await setup.notifier.refresh();
    await online(setup);
    expect(recorder.said, isEmpty);
  });

  for (final lock in [false, true]) {
    final name = lock ? 'the vote given to it' : 'the same pick tapped again';
    test('a lost pick going again, and $name: one vote, so one loss and one '
        'landing', () async {
      final setup = await phone('me_voting_unpicked');
      setup.failPost('/vote/');
      await setup.notifier.pickVote(29);
      final posts = hold(setup, '/vote/');
      setup.networkBack();
      await setup.settle();
      expect(setup.game.tapOf(OutboxLane.vote), TapState.sending);
      if (lock) {
        unawaited(setup.notifier.lockVote(29));
        await setup.settle();
        expect(posts.length, 2, reason: 'the lock bypasses the pending pick');
        posts.lose(1);
      } else {
        expect(await setup.notifier.pickVote(29), const Queued());
      }
      posts.lose();
      setup.http.stopHolding(
        method: 'POST',
        path: '/onuw/games/${setup.gameId}/vote/',
      );
      await online(setup);
      expect(setup.game.tapOf(OutboxLane.vote), TapState.lost);
      expect(recorder.said, ['lost vote']);
      setup.answerPost(
        '/vote/',
        lock ? 'game/vote_locked' : 'game/vote_repicked',
      );
      await online(setup);
      expect(recorder.said, ['lost vote', 'landed vote']);
    });
  }

  test('two copies of a lost tap answered as taken: one landing', () async {
    final setup = await lost(_taps[PlayerTap.vote]!);
    final posts = hold(setup, '/vote/');
    setup.answerPost('/vote/', 'game/vote_locked');
    setup.networkBack();
    await setup.settle();
    setup.networkBack();
    await setup.settle();
    expect(posts.length, 2);
    posts.releaseAll();
    await setup.settle();
    expect(recorder.said, ['lost vote', 'landed vote']);
  });

  test('a read that shows the lost tap stored is its landing', () async {
    final setup = await lost(_taps[PlayerTap.vote]!);
    setup.answerMe(
      withValues(recordedMe('me_voting_unpicked'), {
        'my_vote': {'target_player_id': 29, 'locked': true},
      }),
    );
    await setup.notifier.refresh();
    await online(setup);
    expect(recorder.said, ['lost vote', 'landed vote']);
  });

  test("the Doppelganger's lost copy, stored: the read that opens her next "
      'turn is its landing', () async {
    final setup = await phone('me_choose_prompt_doppelganger_look');
    setup.failPost('/action/');
    await _chooses(setup, 1);
    setup.answerMe(recordedMe('me_choose_doppelganger_followup'));
    await setup.notifier.refresh();
    await setup.settle();
    expect(setup.game.me.prompt!.chosen, 1);
    expect(recorder.said, ['lost choose', 'landed choose']);
  });

  test('a lost tap whose stage is over is one loss and no landing', () async {
    final setup = await lost(_taps[PlayerTap.ready]!);
    setup.answerMe(
      withValues(recordedMe('me_voting_unpicked'), {
        'game_id': setup.gameId,
        'player_id': setup.game.server.playerId,
      }),
    );
    await setup.notifier.refresh();
    await online(setup);
    expect(setup.game.server.phase.name, 'voting');
    expect(recorder.said, ['lost ready']);
  });

  test('a lost choose whose night ends without it is one loss and no '
      'landing', () async {
    final setup = await lost(_taps[PlayerTap.choose]!);
    setup.answerMe(
      withValues(recordedMe('me_discussion_choose_robber'), {
        'game_id': setup.gameId,
        'player_id': setup.game.server.playerId,
        'night_results': <Map<String, dynamic>>[],
      }),
    );
    await setup.notifier.refresh();
    await online(setup);
    expect(setup.game.server.phase.name, 'discussion');
    expect(recorder.said, ['lost choose']);
  });

  test('nor is the 409 that says so', () async {
    final t = _taps[PlayerTap.vote]!;
    final setup = await lost(t);
    setup.http.answer(
      'POST',
      '/onuw/games/${setup.gameId}/vote/',
      {'detail': 'over', 'code': 'wrong_stage'},
      status: 409,
      offContract: true,
    );
    await online(setup);
    expect(recorder.said, ['lost vote']);
  });

  test('nor is the 409 that says this turn has been chosen: another choose '
      'is stored, a resend of this one is answered as taken', () async {
    final setup = await lost(_taps[PlayerTap.choose]!);
    setup.http.answer(
      'POST',
      '/onuw/games/${setup.gameId}/action/',
      {'detail': 'You have already chosen.', 'code': 'already_chosen'},
      status: 409,
      offContract: true,
    );
    await online(setup);
    expect(recorder.said, ['lost choose']);
  });

  test('a lost tap whose table is gone is one loss and no landing', () async {
    final setup = await lost(_taps[PlayerTap.ready]!);
    setup.http.answer(
      'GET',
      '/onuw/games/${setup.gameId}/me/',
      ContractSamples.map('http/game/me_not_found'),
      status: 404,
    );
    await setup.notifier.refresh();
    await online(setup);
    expect(recorder.said, ['lost ready']);
  });

  group('a newer tap in the place of a lost one', () {
    test('lands for itself: no landing for the lost one', () async {
      final setup = await phone('me_voting_unpicked');
      setup.failPost('/vote/');
      await setup.notifier.pickVote(29);
      setup.answerPost('/vote/', 'game/vote_picked');
      await setup.notifier.pickVote(30);
      await online(setup);
      expect(recorder.said, ['lost vote']);
    });

    test('a copy of the lost one still out, answered as taken: that one '
        'landed too', () async {
      final setup = await lost(_taps[PlayerTap.ready]!);
      final posts = hold(setup, '/ready/');
      setup
        ..answerPost('/ready/', 'game/ready_talk')
        ..networkBack();
      await setup.settle();
      expect(posts.length, 1);
      unawaited(setup.notifier.setReady(false));
      setup.networkBack();
      await setup.settle();
      posts.release();
      await setup.settle();
      expect(recorder.said, ['lost ready', 'landed ready']);
    });
  });

  test('a recorder that throws on both: the tap is told lost, sent again and '
      'lands as ever', () async {
    record(_Throwing());
    final t = _taps[PlayerTap.vote]!;
    final setup = await lost(t);
    setup.answerPost(t.endpoint, 'game/${t.answer}');
    expect(
      await setup.notifier.retry(OutboxLane.vote),
      const Answered(ChooseAnswer.taken),
    );
    expect(setup.game.tapOf(OutboxLane.vote), TapState.landed);
    expect(recorder.said, ['lost vote', 'landed vote']);
  });
}
