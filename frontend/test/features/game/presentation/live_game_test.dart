import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';
import 'package:midnight_village/features/game/presentation/table_screen.dart';
import 'package:midnight_village/features/lobby/domain/where_am_i.dart';
import 'package:midnight_village/features/lobby/presentation/where_am_i_provider.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/from_sample.dart';
import '../../../helpers/contract/sample_sets.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';

/// What `/me/table/` answers while [me]'s game runs.
TableView tableDuring(GameMe me) => TableView.fromMyTable(
  FromSample.myTable(
    serverMyTable(
      code: me.lobbyCode,
      status: me.phase == GamePhase.results ? 'finished' : 'in_game',
      isHost: me.isHost,
      gameId: me.gameId,
      phase: me.phase.server,
    ),
  ),
);

/// A recorded game socket event.
Map<String, dynamic> event(String name) => ContractSamples.map('ws/game/$name');

/// [me] with its prompt's values changed (a state the recorder has no
/// sample of yet, reached by changing values only).
Map<String, dynamic> withPrompt(
  Map<String, dynamic> me,
  Map<String, dynamic> values,
) => withValues(me, {
  'action_prompt': withValues(
    (me['action_prompt'] as Map).cast<String, dynamic>(),
    values,
  ),
});

/// Everything on screen, to compare two phones.
Object view(LiveGame game) {
  final me = game.me;
  return (
    screenFor(tableDuring(game.server), me: me),
    me.phase,
    me.window,
    me.stage,
    me.deadline,
    me.progress,
    me.ready,
    me.myVote,
    me.prompt?.stage,
    me.prompt?.used,
    me.nightResultCount,
    me.isHost,
    [for (final lane in game.unsent) lane.name].join(','),
  );
}

void main() {
  Future<LiveGameSetup> phone(
    String meName, {
    DateTime Function()? clock,
    Map<String, dynamic>? body,
  }) async {
    final setup = LiveGameSetup.create(
      body ?? recordedMe(meName),
      clock: clock,
    );
    addTearDown(setup.dispose);
    await setup.load();
    await setup.settle();
    return setup;
  }

  group('a phone that (re)starts lands from /me/ and /me/table/ alone', () {
    test('every recorded /me/: the screen stated for it', () async {
      for (final MapEntry(key: name, value: expected) in meScreens.entries) {
        final setup = await phone(name);
        expect(setup.screen!.screen, expected, reason: name);
        expect(setup.screen!.gameId, setup.gameId, reason: name);
        expect(setup.meFetches, 1, reason: '$name: one fetch, no events');
      }
    });

    test('an event alone never moves the screen: /me/ does', () async {
      final setup = await phone('me_talk_ready');
      setup.answerMe(recordedMe('me_talk_ready'));
      setup.ws.addServerEvent(event('phase_change_voting'));
      await setup.settle();
      expect(setup.meFetches, 2, reason: 'the event asked for /me/');
      expect(setup.screen!.screen, AppScreen.talk);
      setup.answerMe(recordedMe('me_voting_picked'));
      setup.ws.addServerEvent(event('progress_vote_open'));
      await setup.settle();
      expect(setup.screen!.screen, AppScreen.vote);
    });
  });

  group('events in any order, repeated or dropped; replies late', () {
    // Window 2 closing into the talk, as every seat heard it
    // (ws_sequence/window_2), one recorded event per type; the seat's own
    // view (`me`) is its view of the talk.
    const byType = {
      'progress': 'progress_talk_open',
      'night_window': 'night_window_2',
      'phase_change': 'phase_change_discussion',
      'me': 'own_view',
    };
    const fetching = {'night_window_2', 'phase_change_discussion', 'own_view'};
    Object heardEvent(String name) => name == 'own_view'
        ? GameEvents.ownView(recordedMe('me_discussion_choose_seer'))
        : ContractSamples.map('ws/game/$name');
    final heard = ContractSamples.sequence('ws_sequence/window_2')['Ana']!;

    for (var seed = 0; seed < 16; seed++) {
      test('seed $seed: the state of a phone that just started', () async {
        final random = Random(seed);
        final live = await phone('me_choose_prompt_seer');
        final held = live.http.hold(
          method: 'GET',
          path: '/onuw/games/${live.gameId}/me/',
        );
        final events = [
          for (final type in heard)
            for (var copies = random.nextInt(3); copies > 0; copies--)
              byType[type]!,
        ]..shuffle(random);
        // The server moves on just before one event that announces it (the
        // events before it may be dropped, repeated or out of order).
        events.add(byType[heard[random.nextInt(heard.length)]]!);
        final announce = [
          for (final (i, e) in events.indexed)
            if (fetching.contains(e)) i,
        ];
        final moveAt = announce.isEmpty
            ? events.length
            : announce[random.nextInt(announce.length)];
        if (announce.isEmpty) events.add('phase_change_discussion');
        for (final (i, name) in events.indexed) {
          if (i == moveAt) {
            live.answerMe(recordedMe('me_discussion_choose_seer'));
          }
          live.ws.addServerEvent(heardEvent(name));
          // Replies cross the network late, in their own time.
          if (random.nextBool()) {
            await live.settle();
            if (held.length > 0) held.release();
          }
          if (random.nextBool()) await live.settle();
        }
        // Every reply still on its way arrives (each may bring the next).
        for (var i = 0; i < 10; i++) {
          await live.settle();
          held.releaseAll();
        }
        await live.settle();
        final cold = await phone('me_discussion_choose_seer');
        expect(view(live.game), view(cold.game));
        expect(live.screen!.screen, AppScreen.talk);
      });
    }

    test('progress applies in place; a fetch has the last word', () async {
      final setup = await phone('me_discussion_choose_villager');
      setup.ws.addServerEvent(withValues(event('progress_talk'), {'done': 3}));
      setup.ws.addServerEvent(withValues(event('progress_talk'), {'done': 3}));
      expect(setup.game.me.progress!.done, 3);
      expect(setup.meFetches, 1, reason: 'same stage: no fetch');
      setup.ws.addServerEvent(event('progress_vote_open'));
      await setup.settle();
      expect(setup.meFetches, 2, reason: 'another stage: behind, fetch');
      expect(
        setup.game.me.progress,
        FromSample.progress(
          'talk',
          done: 0,
          needed: 5,
          pending: [for (final seat in setup.game.me.seats) seat.id],
        ),
      );
    });

    test('presence, and a host change also asks for the table', () async {
      final setup = await phone('me_discussion_choose_villager');
      setup.ws.addServerEvent(event('player_presence_disconnected'));
      final presence = event('player_presence_disconnected');
      expect(setup.game.presence[presence['player_id']], isFalse);
      final tables = setup.tableFetches;
      final self = setup.game.me.playerId; // `player_id` in /me/
      setup.ws.addServerEvent(
        withValues(event('host_changed_handover'), {'host_id': self}),
      );
      await setup.settle();
      expect(setup.game.me.hostId, self);
      expect(setup.game.me.isHost, isTrue, reason: 'the host is this phone');
      expect(setup.game.hostNotice, isNotNull);
      expect(setup.tableFetches, greaterThan(tables));
      setup.notifier.clearHostNotice();
      expect(setup.game.hostNotice, isNull);
    });
  });

  group('the Doppelganger: look, fetch, follow-up', () {
    test('after her look every phone fetches; her board arms again', () async {
      final look = recordedMe('me_choose_prompt_doppelganger_look');
      final followUp = recordedMe('me_choose_doppelganger_followup');
      final setup = await phone('', body: look);
      setup
        ..answerPost('/action/', 'game/choose_submitted_doppelganger_look')
        ..answerMe(followUp);
      final stage = setup.game.me.stage!;
      final first = setup.notifier.choose(stage, const [PlayerPick(33)]);
      expect(setup.game.me.prompt!.used, isTrue, reason: 'Chosen on the tap');
      expect((await first).forBoard, ChooseAnswer.taken);
      await setup.settle();
      expect(
        setup.meFetches,
        2,
        reason: 'its answer says a turn follows (chooses_left 1): one fetch',
      );
      // Her follow-up: the same stage, a new turn, not chosen.
      expect(setup.game.me.prompt!.turn, 1);
      expect(setup.game.me.prompt!.used, isFalse);
      // Her second choose goes out, and is shown chosen at once.
      setup.answerPost('/action/', 'game/choose_submitted_window1_second');
      final second = setup.notifier.choose(stage, const [
        CenterPick(0),
        CenterPick(2),
      ]);
      expect(setup.game.me.prompt!.used, isTrue);
      expect((await second).forBoard, ChooseAnswer.taken);
      await setup.settle();
      expect(setup.posts('/action/'), 2);
      expect(setup.meFetches, 2, reason: 'nothing left to choose: no fetch');
      expect(setup.game.me.prompt!.used, isTrue);
    });

    test('any other phone in window 1 has nothing to send: a choose is '
        'declined on the phone, nothing goes out', () async {
      final sleeper = recordedMe('me_choose_prompt_window1_sleeper');
      final setup = await phone('', body: sleeper);
      expect(setup.game.me.prompt!.sleeps, isTrue);
      final outcome = await setup.notifier.choose(setup.game.me.stage!, const [
        SelfPick(),
      ]);
      await setup.settle();
      expect(outcome, isA<Declined>());
      expect(setup.posts('/action/'), 0);
    });
  });

  group('a choose is never sent twice for one turn', () {
    const picks = [CenterPick(0), CenterPick(2)];

    test('a double tap while it is out is declined, locally', () async {
      final setup = await phone('me_choose_prompt_seer');
      setup.answerPost('/action/', 'game/choose_submitted_seer');
      final posts = setup.http.hold(
        method: 'POST',
        path: '/onuw/games/${setup.gameId}/action/',
      );
      final stage = setup.game.me.stage!;
      final first = setup.notifier.choose(stage, picks);
      final second = await setup.notifier.choose(stage, picks);
      expect(second, isA<Declined>());
      expect((second as Declined).reason, DeclineReason.alreadyChosen);
      await setup.settle();
      posts.releaseAll();
      await first;
      final third = await setup.notifier.choose(stage, picks);
      expect(third, isA<Declined>(), reason: 'chosen: never again');
      expect(setup.posts('/action/'), 1);
    });

    test('no answer, but it had landed: the next /me/ says so, and nothing is '
        'sent again', () async {
      final setup = await phone('me_choose_prompt_seer');
      setup.failPost('/action/');
      final stage = setup.game.me.stage!;
      expect(
        (await setup.notifier.choose(stage, picks)).forBoard,
        ChooseAnswer.notSent,
      );
      expect(setup.game.me.prompt!.used, isTrue, reason: 'still Chosen');
      // It did arrive: /me/ says chosen 1 (> the request's 0), while the
      // answer to "Try again" is still out.
      setup.http.hold(
        method: 'POST',
        path: '/onuw/games/${setup.gameId}/action/',
      );
      setup.answerMe(recordedMe('me_choose_chosen'));
      final again = await setup.notifier.choose(stage, picks);
      expect(again, isA<Landed>());
      await setup.settle();
      final sent = setup.posts('/action/');
      await setup.wait(testHealTiming.maxRetry * 3);
      expect(setup.posts('/action/'), sent);
      expect(setup.game.me.prompt!.used, isTrue);
    });

    test(
      'Try again after no answer: not landed, the original resent',
      () async {
        final setup = await phone('me_choose_prompt_seer');
        setup.failPost('/action/');
        final stage = setup.game.me.stage!;
        await setup.notifier.choose(stage, picks);
        final firstBody = setup.lastBody('/action/');
        final sent = setup.posts('/action/');
        setup.answerPost('/action/', 'game/choose_submitted_seer');
        // The board's Try again may carry other picks: the original goes.
        final again = await setup.notifier.choose(stage, const [SelfPick()]);
        expect(again.forBoard, ChooseAnswer.taken);
        expect(setup.posts('/action/'), sent + 1);
        expect(setup.lastBody('/action/'), firstBody);
        expect(setup.meFetches, greaterThanOrEqualTo(2), reason: 'and a read');
      },
    );

    test('"Try again" pressed as the line comes back follows the copy that '
        'just left', () async {
      final setup = await phone('me_choose_prompt_seer');
      setup.failPost('/action/');
      final stage = setup.game.me.stage!;
      await setup.notifier.choose(stage, picks);
      setup.answerPost('/action/', 'game/choose_submitted_seer');
      final posts = setup.http.hold(
        method: 'POST',
        path: '/onuw/games/${setup.gameId}/action/',
      );
      setup.networkBack();
      await setup.settle();
      expect(setup.game.tapOf(OutboxLane.choose), TapState.sending);
      final sent = setup.posts('/action/');
      final again = setup.notifier.choose(stage, picks);
      await setup.settle();
      expect(setup.posts('/action/'), sent);
      posts.releaseAll();
      expect((await again).forBoard, ChooseAnswer.taken);
    });

    test('refused (4xx): armed again', () async {
      final setup = await phone('me_choose_prompt_seer');
      setup.answerPost('/action/', 'game/choose_bad_request', status: 400);
      final answer = await setup.notifier.choose(setup.game.me.stage!, picks);
      expect(answer.forBoard, ChooseAnswer.refused);
      expect(setup.game.me.prompt!.used, isFalse);
    });

    test('not stored (409 wrong_stage): neither done nor lost until the '
        'fetch lands, and sent once', () async {
      final setup = await phone('me_choose_prompt_seer');
      setup.answerPost('/action/', 'game/choose_wrong_stage', status: 409);
      setup.answerMe(recordedMe('me_discussion_choose_seer'));
      final fetches = setup.http.hold(
        method: 'GET',
        path: '/onuw/games/${setup.gameId}/me/',
      );
      final answer = await setup.notifier.choose(setup.game.me.stage!, picks);
      expect(answer.forBoard, ChooseAnswer.stale);
      expect(setup.game.tapOf(OutboxLane.choose), TapState.notStored);
      expect(setup.game.outbox.hasTapsOnTheWay, isFalse);
      await setup.settle();
      expect(setup.game.tapOf(OutboxLane.choose), TapState.notStored);
      fetches.releaseAll();
      await setup.settle();
      expect(setup.game.me.phase, GamePhase.discussion);
      expect(setup.game.tapOf(OutboxLane.choose), TapState.none);
      expect(setup.posts('/action/'), 1);
    });

    test('an older /me/ landing after the answer does not re-arm', () async {
      final setup = await phone('me_choose_prompt_seer');
      final fetches = setup.http.hold(
        method: 'GET',
        path: '/onuw/games/${setup.gameId}/me/',
      );
      // A fetch leaves before the choose (it will say chosen 0).
      setup.resume(); // the app comes back: a read
      await setup.settle();
      expect(fetches.length, 1);
      setup.answerPost('/action/', 'game/choose_submitted_seer');
      await setup.notifier.choose(setup.game.me.stage!, picks);
      setup.answerMe(recordedMe('me_choose_chosen'));
      await setup.settle();
      fetches.release(); // the old reply: chosen 0, no result
      await setup.settle();
      expect(setup.game.server.prompt!.used, isFalse);
      expect(setup.game.me.prompt!.used, isTrue);
      expect(setup.game.me.report.saw, isA<SeerPlayerResult>(), reason: 'kept');
      // The next /me/ (an event, a reconnect) lists it itself.
      setup.resume();
      await setup.settle();
      fetches.releaseAll();
      await setup.settle();
      expect(setup.game.server.prompt!.used, isTrue);
      expect(setup.game.server.report.saw, isA<SeerPlayerResult>());
    });
  });

  group('a result settled at the choose comes with its answer', () {
    test('the Seer sees her card at once: one request, no /me/', () async {
      final setup = await phone('me_choose_prompt_seer');
      setup.answerPost('/action/', 'game/choose_submitted_seer');
      final fetches = setup.meFetches;
      expect(setup.game.me.report.saw, isNull);

      final answer = await setup.notifier.choose(setup.game.me.stage!, const [
        PlayerPick(0),
      ]);
      await setup.settle();

      expect(answer.forBoard, ChooseAnswer.taken);
      expect(setup.posts('/action/'), 1);
      expect(setup.meFetches, fetches, reason: 'the answer says it all');
      final saw = setup.game.me.report.saw;
      expect(saw, isA<SeerPlayerResult>());
      expect((saw! as SeerPlayerResult).role, RoleId.werewolf);
      expect(setup.game.me.nightResultCount, 1);
      // On "You"'s held face, first, as My night shows it.
      final you = setup.game.me.report.you(setup.game.me.prompt!);
      expect(you.pages.first.lines, saw.page.lines);
    });

    test('the Robber learns her new card at once', () async {
      final setup = await phone('me_choose_prompt_robber');
      setup.answerPost('/action/', 'game/choose_submitted_robber');
      final fetches = setup.meFetches;
      await setup.notifier.choose(setup.game.me.stage!, const [PlayerPick(0)]);
      await setup.settle();
      expect(setup.meFetches, fetches);
      expect(setup.game.me.report.saw, isA<RobbedResult>());
    });

    test(
      'an older server answers its status alone: /me/ is read as before',
      () async {
        final setup = await phone('me_choose_prompt_seer');
        setup.http.answer(
          'POST',
          '/onuw/games/${setup.gameId}/action/',
          {'status': 'submitted'},
          offContract: true, // the answer before night-result-now
        );
        setup.answerMe(recordedMe('me_choose_chosen'));
        final fetches = setup.meFetches;
        await setup.notifier.choose(setup.game.me.stage!, const [
          PlayerPick(0),
        ]);
        await setup.settle();
        expect(setup.meFetches, fetches + 1);
        expect(setup.game.me.report.saw, isA<SeerPlayerResult>());
      },
    );

    test('a choose for a stage that is over is declined, not sent', () async {
      final setup = await phone('me_choose_prompt_seer');
      final answer = await setup.notifier.choose('w1.000000000007', const [
        CenterPick(0),
        CenterPick(2),
      ]);
      expect(answer, isA<Declined>());
      expect(setup.posts('/action/'), 0);
    });
  });

  group('ready and vote go out in tap order', () {
    test('ready toggled three times: one request, the latest shown', () async {
      final setup = await phone('me_discussion_choose_villager');
      setup.answerPost('/ready/', 'game/ready_talk');
      final posts = setup.http.hold(
        method: 'POST',
        path: '/onuw/games/${setup.gameId}/ready/',
      );
      final first = setup.notifier.setReady(true);
      expect(setup.game.me.ready, isTrue);
      expect(await setup.notifier.setReady(false), isA<Queued>());
      expect(setup.game.me.ready, isFalse);
      expect(await setup.notifier.setReady(true), isA<Queued>());
      await setup.settle();
      posts.releaseAll();
      await first;
      await setup.settle();
      expect(setup.posts('/ready/'), 1, reason: 'the latest is what was sent');
      expect(setup.game.me.ready, isTrue);
    });

    test('ready, then not: both go, in that order', () async {
      final setup = await phone('me_discussion_choose_villager');
      setup.answerPost('/ready/', 'game/ready_talk');
      final posts = setup.http.hold(
        method: 'POST',
        path: '/onuw/games/${setup.gameId}/ready/',
      );
      final first = setup.notifier.setReady(true);
      await setup.notifier.setReady(false);
      await setup.settle();
      expect(posts.length, 1, reason: 'one in flight at a time');
      setup.answerPost('/ready/', 'game/ready_talk_off');
      await setup.settle();
      posts.release();
      await first;
      await setup.settle();
      await setup.settle();
      posts.releaseAll();
      await setup.settle();
      final sent = [
        for (final r in setup.http.requests)
          if (r.path.endsWith('/ready/')) (r.data as Map)['ready'],
      ];
      expect(sent, [true, false]);
      expect(setup.game.me.ready, isFalse);
    });

    test('an echo that differs from the tap fetches /me/', () async {
      final setup = await phone('me_discussion_choose_villager');
      setup.answerPost('/ready/', 'game/ready_talk_off'); // echoes false
      await setup.notifier.setReady(true);
      await setup.settle();
      expect(setup.meFetches, 2);
    });

    test('a lock leaves before the pick returns', () async {
      final setup = await phone('me_voting_picked');
      setup.answerPost('/vote/', 'game/vote_repicked'); // echoes 29
      final posts = setup.http.hold(
        method: 'POST',
        path: '/onuw/games/${setup.gameId}/vote/',
      );
      final pick = setup.notifier.pickVote(29);
      expect(setup.game.me.myVote, const MyVote.local(29, locked: false));
      final lock = setup.notifier.lockVote(29);
      expect(setup.game.me.myVote, const MyVote.local(29, locked: true));
      setup.answerPost('/vote/', 'game/vote_locked');
      await setup.settle();
      expect(setup.posts('/vote/'), 2);
      posts.release(1);
      await lock;
      posts.release();
      await pick;
      await setup.settle();
      await setup.settle();
      posts.releaseAll();
      await setup.settle();
      final sent = [
        for (final r in setup.http.requests)
          if (r.path.endsWith('/vote/')) (r.data as Map)['lock'],
      ];
      expect(sent, [false, true]);
      expect(setup.lastBody('/vote/'), {
        'target_player_id': 29,
        'lock': true,
        'stage': setup.game.me.stage,
        'asked': isA<int>(),
      });
    });

    test('a pick echoed for another target fetches /me/', () async {
      final setup = await phone('me_voting_picked');
      setup.answerPost('/vote/', 'game/vote_picked'); // echoes 30
      await setup.notifier.pickVote(31);
      await setup.settle();
      expect(setup.meFetches, 2);
    });

    test('refused: back to the pick the server has', () async {
      final setup = await phone('me_voting_picked');
      setup.answerPost('/vote/', 'game/vote_self', status: 400);
      await setup.notifier.pickVote(27);
      expect(setup.game.me.myVote, const MyVote.local(29, locked: false));
    });

    test('locked: nothing more is sent', () async {
      final setup = await phone('me_voting_locked');
      expect(await setup.notifier.pickVote(29), isA<Declined>());
      expect(setup.posts('/vote/'), 0);
    });

    test(
      'looking cannot be taken back; looking twice is one request',
      () async {
        final setup = await phone('me_look_stage');
        expect(await setup.notifier.setReady(false), isA<Declined>());
        setup.answerPost('/ready/', 'game/ready_look');
        await setup.notifier.setReady(true);
        expect(await setup.notifier.setReady(true), isA<Declined>());
        expect(setup.posts('/ready/'), 1);
        expect(setup.lastBody('/ready/'), {
          'ready': true,
          'stage': setup.game.me.stage,
          'asked': isA<int>(),
        });
      },
    );
  });

  group('"Try again" belongs to its stage', () {
    test('kept as tapped, sent again unchanged', () async {
      final setup = await phone('me_discussion_choose_villager');
      setup.failPost('/ready/');
      await setup.notifier.setReady(true);
      expect(setup.game.me.ready, isTrue);
      expect(setup.game.unsent, {OutboxLane.ready});
      final (sent, body) = (setup.posts('/ready/'), setup.lastBody('/ready/'));
      setup.answerPost('/ready/', 'game/ready_talk');
      expect(
        (await setup.notifier.retry(OutboxLane.ready)).forBoard,
        ChooseAnswer.taken,
      );
      expect(setup.game.unsent, isEmpty);
      expect(setup.posts('/ready/'), sent + 1);
      expect(setup.lastBody('/ready/'), body);
    });

    test('an unsent tap dies with its stage', () async {
      final setup = await phone('me_look_stage');
      setup.failPost('/ready/');
      await setup.notifier.setReady(true);
      expect(setup.game.unsent, {OutboxLane.ready});
      setup.answerMe(recordedMe('me_choose_prompt_seer'));
      setup.ws.addServerEvent(event('night_window_2'));
      await setup.settle();
      expect(setup.game.unsent, isEmpty);
      expect(setup.game.me.ready, isNull);
      final sent = setup.posts('/ready/');
      expect(await setup.notifier.retry(OutboxLane.ready), isA<Declined>());
      await setup.wait(testHealTiming.maxRetry * 3);
      expect(setup.posts('/ready/'), sent);
    });
  });

  group('healing a missed close, by the server clock', () {
    // Window 2's deadline in the seer's recorded /me/.
    final deadline = DateTime.parse(
      recordedMe('me_choose_prompt_seer')['deadline'] as String,
    );

    test('past the deadline: fetch, then poll until the stage moves', () async {
      final me = recordedMe('me_choose_prompt_seer');
      final setup = LiveGameSetup.create(
        me,
        // The phone's clock is far off; the server's Date decides.
        clock: () => DateTime.utc(2030),
      );
      addTearDown(setup.dispose);
      setup.answerMe(me, serverDate: deadline);
      await setup.load();
      await setup.wait(const Duration(milliseconds: 100));
      expect(setup.meFetches, greaterThan(2), reason: 'polling');
      setup.answerMe(
        recordedMe('me_discussion_choose_seer'),
        serverDate: deadline.subtract(const Duration(hours: 1)),
      );
      await setup.wait(const Duration(milliseconds: 60));
      final moved = setup.meFetches;
      await setup.wait(const Duration(milliseconds: 100));
      expect(setup.meFetches, moved, reason: 'a new stage: no polling');
      expect(setup.game.me.phase, GamePhase.discussion);
    });

    test("before the deadline by the server's clock: nothing", () async {
      final me = recordedMe('me_choose_prompt_seer');
      final setup = LiveGameSetup.create(me, clock: () => DateTime.utc(2030));
      addTearDown(setup.dispose);
      setup.answerMe(
        me,
        serverDate: deadline.subtract(const Duration(minutes: 1)),
      );
      await setup.load();
      await setup.wait(const Duration(milliseconds: 100));
      expect(setup.meFetches, 1);
    });

    test('a drop, the socket back, and a resume each fetch /me/ and the '
        'table', () async {
      final setup = await phone('me_talk_ready');
      final tables = setup.tableFetches;
      // The moment the socket drops (the read renews a sign-in that ran out,
      // without which the socket cannot open again), and again when it is back.
      setup.drop();
      await setup.settle();
      expect(setup.meFetches, 2, reason: 'one read as it drops, not two');
      setup.triesAgain();
      await setup.settle();
      expect(setup.meFetches, 3, reason: 'still down: each try reads');
      setup.back();
      await setup.settle();
      expect(setup.meFetches, 4, reason: 'and again when it is open');
      setup.drop();
      await setup.settle();
      expect(setup.meFetches, 5, reason: 'a second drop reads again');
      setup.back();
      await setup.settle();
      setup.resume();
      await setup.settle();
      expect(setup.meFetches, 7);
      expect(setup.tableFetches, greaterThanOrEqualTo(tables + 5));
    });
  });

  group('the screen never sticks, never flickers', () {
    test('a first /me/ that failed is fetched again', () async {
      final me = recordedMe('me_talk_ready');
      final setup = LiveGameSetup.create(me);
      addTearDown(setup.dispose);
      setup.http.answer(
        'GET',
        '/onuw/games/${setup.gameId}/me/',
        'Bad Gateway',
        status: 502,
      );
      await expectLater(setup.load(), throwsA(anything));
      setup.answerMe(me);
      await setup.wait(const Duration(milliseconds: 60));
      expect(setup.game.me.phase, GamePhase.discussion);
    });

    test('a /me/ without stage mid-game is a failed fetch: healed, the '
        'screen and an unsent tap kept', () async {
      final me = recordedMe('me_discussion_choose_villager');
      final setup = await phone('me_discussion_choose_villager');
      setup.failPost('/ready/');
      await setup.notifier.setReady(true);
      expect(setup.game.unsent, {OutboxLane.ready});
      setup.http.answer(
        'GET',
        '/onuw/games/${setup.gameId}/me/',
        Map.of(me)..remove('stage'),
        offContract: true,
      );
      await setup.notifier.refresh();
      await setup.settle();
      expect(setup.game.fetchFailing, isTrue);
      expect(setup.game.me.phase, GamePhase.discussion);
      expect(setup.game.unsent, {OutboxLane.ready});
      expect(setup.screen!.screen, AppScreen.talk);
      // The next answer is whole again: healed by itself.
      setup.answerMe(me);
      await setup.wait(const Duration(milliseconds: 200));
      expect(setup.game.fetchFailing, isFalse);
      expect(setup.game.unsent, {OutboxLane.ready});
    });

    test(
      'while /me/ and the table are fetched again, the screen holds',
      () async {
        final setup = await phone('me_talk_ready');
        expect(setup.screen!.screen, AppScreen.talk);
        final fetches = setup.http.hold(
          method: 'GET',
          path: '/onuw/games/${setup.gameId}/me/',
        );
        final tables = setup.http.hold(method: 'GET', path: '/me/table/');
        setup.reconnect();
        await setup.settle();
        expect(fetches.length + tables.length, greaterThan(0));
        expect(setup.screen!.screen, AppScreen.talk);
        await setup.settle();
        fetches.releaseAll();
        await setup.settle();
        tables.releaseAll();
        await setup.settle();
        expect(setup.screen!.screen, AppScreen.talk);
      },
    );

    test(
      'a /me/ ahead of the table moves the table with it; nothing asked',
      () async {
        final setup = await phone('me_talk_ready');
        final tables = setup.tableFetches;
        // The server moved to the vote: the table is in that game's vote.
        setup.answerMe(recordedMe('me_voting_picked'), table: false);
        await setup.notifier.refresh();
        await setup.settle();
        expect(setup.tableFetches, tables, reason: 'a stage change is no seat');
        expect(
          setup.container.read(myTableProvider).value?.gamePhase,
          GamePhase.voting,
        );
        expect(setup.screen!.screen, AppScreen.vote, reason: '/me/ is ahead');
      },
    );

    test(
      'a read of the seat out when /me/ moves past the table is asked '
      'again, never dropped by a seat from /me/ (seat model, seat_drop)',
      () async {
        final setup = await phone('me_voting_picked');
        setup.answerResults();
        final reads = setup.http.hold(method: 'GET', path: '/me/table/');
        final tables = setup.tableFetches;
        // The app comes back: where it sits is asked (it may have moved on:
        // play again while it slept), and /me/ too.
        setup.answerMe(recordedMe('me_results'));
        setup.resume();
        await setup.settle();
        expect(setup.game.server.phase, GamePhase.results);
        // /me/ is past the table, but a read is out: asked again, not seeded.
        expect(setup.tableFetches, tables + 2);
        expect(setup.container.read(myTableProvider).isLoading, isTrue);
        setup.http.stopHolding(method: 'GET', path: '/me/table/');
        reads.releaseAll();
        await setup.settle();
        expect(
          setup.container.read(myTableProvider).value?.status,
          TableStatus.finished,
          reason: 'what the server said',
        );
      },
    );

    test('at the results the table is finished, so play again seats the '
        'phone with no read', () async {
      final setup = await phone('me_voting_picked');
      setup.answerResults();
      // Its own view of the end, on its socket: the table moves with it.
      setup.ws.addServerEvent(GameEvents.ownView(recordedMe('me_results')));
      await setup.settle();
      expect(
        setup.container.read(myTableProvider).value?.status,
        TableStatus.finished,
      );
      final tables = setup.tableFetches;
      final reads = setup.meFetches;
      setup.ws.addServerEvent(event('play_again'));
      await setup.settle();
      expect(setup.tableFetches, tables);
      expect(setup.meFetches, reads, reason: 'nothing of the old game read');
      expect(setup.screen!.screen, AppScreen.table);
    });

    test('a table ahead of /me/ asks for /me/', () async {
      final setup = await phone('me_talk_ready');
      setup.answerMe(recordedMe('me_voting_picked'));
      // Only the table hears of it (a lobby event).
      setup.container.invalidate(myTableProvider);
      await setup.wait(const Duration(milliseconds: 20));
      expect(setup.game.me.phase, GamePhase.voting);
    });

    test(
      'a new deal: the table names the new game, which replaces it',
      () async {
        final setup = await phone('me_talk_ready');
        final next = recordedMe('me_choose_prompt_window1_sleeper');
        setup.http.answer('GET', '/onuw/games/${next['game_id']}/me/', next);
        setup.answerTable(tableOf(next));
        setup.ws.addServerEvent(event('play_again'));
        await setup.settle();
        await setup.settle();
        expect(
          setup.screen,
          TableScreen(AppScreen.nightBoard, gameId: next['game_id'] as String),
        );
      },
    );

    test('a game that is gone: 01, the table says so too', () async {
      final setup = await phone('me_talk_ready');
      setup.http.answer(
        'GET',
        '/onuw/games/${setup.gameId}/me/',
        ContractSamples.load('http/game/me_not_found'),
        status: 404,
      );
      setup.answerTable(ContractSamples.map('http/lobby/my_table_none'));
      await setup.notifier.refresh();
      await setup.settle();
      expect(setup.game.tableClosed, isTrue);
      expect(setup.screen!.screen, AppScreen.join);
    });
  });

  group('local steps cannot strand a phone', () {
    test('the deck: open at the table; a deal or play again ends it', () async {
      final setup = await phone('me_talk_ready');
      final waiting = ContractSamples.map('http/lobby/my_table_waiting');
      (waiting['table'] as Map)['is_host'] = true;
      setup.answerTable(waiting);
      setup.container.invalidate(myTableProvider);
      await setup.settle();
      expect(setup.screen!.screen, AppScreen.table);
      setup.container
          .read(localStepsProvider.notifier)
          .openDeck(FromSample.myTable(waiting)!);
      expect(setup.screen!.screen, AppScreen.deck);
      // The deal: the table plays this game now.
      setup.answerTable(tableOf(recordedMe('me_talk_ready')));
      setup.container.invalidate(myTableProvider);
      await setup.settle();
      expect(setup.screen!.screen, AppScreen.talk);
      // Play again: waiting again, after another game: the table, not 03.
      final again = ContractSamples.map('http/lobby/my_table_after_play_again');
      (again['table'] as Map)['is_host'] = true;
      setup.answerTable(again);
      setup.container.invalidate(myTableProvider);
      await setup.settle();
      expect(setup.screen!.screen, AppScreen.table);
    });
  });

  group('the rest', () {
    test('My night held: every result acknowledged, once', () async {
      final setup = await phone('me_talk_ready');
      setup.answerPost('/night-results/seen/', 'game/night_results_seen');
      await setup.notifier.acknowledgeNightResults();
      expect(setup.lastBody('/night-results/seen/'), {'seen': 1});
      expect(setup.game.me.hasUnseenResults, isFalse);
      expect(await setup.notifier.acknowledgeNightResults(), isA<Declined>());
      expect(setup.posts('/night-results/seen/'), 1);
    });

    test('a phone with nothing to acknowledge still sends its count', () async {
      final setup = await phone('me_discussion_choose_villager');
      setup.answerPost('/night-results/seen/', 'game/night_results_seen');
      await setup.notifier.acknowledgeNightResults();
      expect(setup.lastBody('/night-results/seen/'), {'seen': 0});
    });

    test('play again asks the server, then where the table is', () async {
      final setup = await phone('me_voting_locked');
      setup.http.answer(
        'POST',
        '/lobbies/${setup.game.server.lobbyCode}/play-again/',
        ContractSamples.load('http/lobby/play_again'),
      );
      final tables = setup.tableFetches;
      await setup.notifier.playAgain();
      await setup.settle();
      expect(setup.tableFetches, tables + 1);
    });
  });
}
