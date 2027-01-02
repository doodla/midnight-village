import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/config/env.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/game_socket.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/mock_websocket.dart';

typedef Json = Map<String, dynamic>;

void main() {
  const timing = HealTiming();
  late MockWebSocketChannel wire;
  late LiveGameSetup s;
  late FakeAsync time;
  void settle() => time.elapse(Duration.zero);
  void offer() => wire.addServerEvent(ContractSamples.map('ws/game/actions'));
  void reply(String kind, int id) => wire.addServerEvent(
    jsonEncode(
      withValues(ContractSamples.map('ws/game/action_reply_$kind'), {'id': id}),
    ),
  );
  Json command([int i = 0]) =>
      jsonDecode(wire.sentMessages[i] as String) as Json;

  void play(
    void Function() body, {
    String me = 'me_voting_unpicked',
    bool enabled = true,
    bool acceptsSends = true,
  }) {
    fakeAsync((clock) {
      time = clock;
      s = LiveGameSetup.create(
        recordedMe(me),
        timing: timing,
        channels: (_) => wire = _AnswerProbes(acceptsSends: acceptsSends),
      );
      unawaited(s.load());
      settle();
      if (enabled) offer();
      body();
      s.dispose();
      settle();
      expect(playerRequestsOut.value, 0);
    });
  }

  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    addTearDown(binding.reset);
    ReconnectingWebSocket.forgetTheBeat();
  });

  test('no offer, unknown version or disabled feature keeps HTTP', () {
    play(() {
      s.answerPost('/vote/', 'game/vote_locked');
      wire.addOffContractEvent({'type': 'actions', 'version': 2});
      if (!Env.gameSocketActions) offer();
      unawaited(s.notifier.lockVote(29));
      settle();
      expect(wire.sentMessages, isEmpty);
      expect(s.posts('/vote/'), 1);
      expect(s.game.settledMe.myVote, MyVote.local(29, locked: true));
    }, enabled: false);
  });

  if (!Env.gameSocketActions) return;

  test('one private vote, no POST, no response to another or repeated id', () {
    play(() {
      unawaited(s.notifier.lockVote(29));
      settle();
      expect(command(), {
        'type': 'action',
        'id': 1,
        'kind': 'vote',
        'body': {
          'stage': s.game.server.stage,
          'asked': sampleClockStart.millisecondsSinceEpoch,
          'lock': true,
          'target_player_id': 29,
        },
      });
      reply('vote', 2);
      settle();
      expect(s.game.tapOf(OutboxLane.vote), TapState.sending);
      reply('vote', 1);
      reply('refused', 1);
      time.elapse(timing.doubtAfter * 2);
      expect(s.posts('/vote/'), 0);
      expect(s.game.settledMe.myVote, MyVote.local(29, locked: true));
    });
  });

  test('a choose delivers private night results without HTTP', () {
    play(() {
      final stage = s.game.me.prompt!.stage;
      unawaited(s.notifier.choose(stage, [const PlayerPick(27)]));
      settle();
      expect(command()['kind'], 'action');
      expect(command()['body'], {
        'action_type': 'choose',
        'stage': stage,
        'chosen': 0,
        'picks': [
          {'player_id': 27},
        ],
      });
      reply('action', 1);
      settle();
      expect(s.game.me.nightResultCount, 1);
      expect(s.posts('/action/'), 0);
    }, me: 'me_choose_prompt_robber');
  });

  test('a tapped card goes over HTTP, for the socket refuses any action but '
      'a choose; Choose after it goes on the socket', () {
    play(() {
      const cards = <NightPick>[PlayerPick(106)];
      s.http.answer(
        'POST',
        '/onuw/games/${s.gameId}/action/${MockHttpClient.pickOnly}',
        ContractSamples.map('http/game/pick'),
        offContract: true, // recorded, for the address without `#pick`
      );
      final stage = s.game.me.prompt!.stage;
      s.notifier.pick(stage, cards);
      settle();
      expect(wire.sentMessages, isEmpty);
      expect(s.http.picks, hasLength(1));
      expect(s.game.pickHeld, isTrue);
      expect(s.game.me.prompt!.picks, cards);
      unawaited(s.notifier.choose(stage, cards));
      settle();
      expect((command()['body'] as Json)['action_type'], 'choose');
      reply('action', 1);
      settle();
      expect(s.posts('/action/'), 0);
    }, me: 'me_pick');
  });

  test('ready and seen are answered in reverse order', () {
    play(() {
      unawaited(s.notifier.setReady(true));
      unawaited(s.notifier.acknowledgeNightResults());
      settle();
      expect(command()['kind'], 'ready');
      expect(command(1)['kind'], 'night-results/seen');
      reply('seen', 2);
      settle();
      expect(s.game.tapOf(OutboxLane.ready), TapState.sending);
      reply('ready', 1);
      time.elapse(timing.doubtAfter * 2);
      expect(s.game.settledMe.ready, isTrue);
      expect(s.posts('/ready/'), 0);
      expect(s.posts('/night-results/seen/'), 0);
    }, me: 'me_discussion_choose_seer');
  });

  test('a refusal is final', () {
    play(() {
      TapOutcome? answer;
      unawaited(s.notifier.lockVote(29).then((value) => answer = value));
      settle();
      reply('refused', 1);
      time.elapse(timing.doubtAfter * 2);
      expect(answer, const Answered(ChooseAnswer.refused));
      expect(s.posts('/vote/'), 0);
    });
  });

  for (final fault in ['silence', 'drop', '401', '503', 'invalid']) {
    test('$fault: a single HTTP copy wins, late replies cannot undo it', () {
      play(() {
        s.answerPost('/vote/', 'game/vote_locked');
        unawaited(s.notifier.lockVote(29));
        settle();
        final sent = command();
        switch (fault) {
          case 'silence':
            const tick = Duration(milliseconds: 1);
            time.elapse(const Duration(milliseconds: 250) - tick);
            expect(s.posts('/vote/'), 0);
            time.elapse(tick);
          case 'drop':
            unawaited(wire.close());
          default:
            wire.addOffContractEvent(
              withValues(ContractSamples.map('ws/game/action_reply_refused'), {
                'status': int.tryParse(fault) ?? fault,
              }),
            );
        }
        settle();
        expect(s.posts('/vote/'), 1);
        expect(s.lastBody('/vote/'), sent['body']);
        // A reconnect now reads the vote just accepted over HTTP.
        s.answerMe(recordedMe('me_voting_locked'));
        reply('refused', 1);
        time.elapse(timing.doubtAfter * 2);
        expect(s.posts('/vote/'), 1);
        expect(s.game.settledMe.myVote, MyVote.local(29, locked: true));
      });
    });
  }

  for (final (name, target, body) in [
    ('empty', 29, <String, dynamic>{}),
    ('another target', 30, ContractSamples.map('http/game/vote_locked')),
    ('a pick', 29, ContractSamples.map('http/game/vote_repicked')),
    (
      'missing target',
      null,
      ContractSamples.map('http/game/vote_no_one')..remove('target_player_id'),
    ),
    (
      'invalid count',
      29,
      {
        ...ContractSamples.map('http/game/vote_locked'),
        'progress': <String, dynamic>{},
      },
    ),
  ]) {
    test('a 200 lock reply with $name needs evidence from HTTP', () {
      play(() {
        final path = '/onuw/games/${s.gameId}/vote/';
        s.http.answer(
          'POST',
          path,
          withValues(ContractSamples.map('http/game/vote_locked'), {
            'target_player_id': target,
          }),
        );
        final held = s.http.hold(method: 'POST', path: path);
        unawaited(s.notifier.lockVote(target));
        settle();
        wire.addOffContractEvent({
          ...ContractSamples.map('ws/game/action_reply_vote'),
          'body': body,
        });
        settle();
        expect(s.posts('/vote/'), 1);
        expect(s.game.settledMe.myVote, isNull);
        held.releaseAll();
        settle();
        expect(s.game.settledMe.myVote, MyVote.local(target, locked: true));
      });
    });
  }

  test('a slow socket lock can still beat the fallback POST', () {
    play(() {
      s.answerPost('/vote/', 'game/vote_locked');
      final held = s.http.hold(
        method: 'POST',
        path: '/onuw/games/${s.gameId}/vote/',
      );
      unawaited(s.notifier.lockVote(29));
      time.elapse(const Duration(milliseconds: 260));
      expect(s.posts('/vote/'), 1);
      expect(s.game.tapOf(OutboxLane.vote), TapState.sending);
      reply('vote', 1);
      settle();
      expect(s.game.settledMe.myVote, MyVote.local(29, locked: true));
      held.releaseAll();
      settle();
      expect(s.posts('/vote/'), 1);
      expect(s.game.settledMe.myVote, MyVote.local(29, locked: true));
    });
  });

  test('a silent pick has one fallback after 450 ms', () {
    play(() {
      s.answerPost('/vote/', 'game/vote_picked');
      unawaited(s.notifier.pickVote(29));
      time.elapse(const Duration(milliseconds: 449));
      expect(s.posts('/vote/'), 0);
      time.elapse(const Duration(milliseconds: 1));
      expect(s.posts('/vote/'), 1);
      expect(s.lastBody('/vote/'), command()['body']);
    });
  });

  test('a throwing socket falls back immediately', () {
    play(() {
      s.answerPost('/vote/', 'game/vote_locked');
      unawaited(s.notifier.lockVote(29));
      settle();
      expect(s.posts('/vote/'), 1);
      expect(s.game.settledMe.myVote, MyVote.local(29, locked: true));
    }, acceptsSends: false);
  });

  test('a newer time held on the server raises the tap once over HTTP', () {
    play(() {
      s.answerPost('/vote/', 'game/vote_locked');
      unawaited(s.notifier.lockVote(29));
      settle();
      final newest = sampleClockStart.millisecondsSinceEpoch + 1000;
      wire.addOffContractEvent(
        withValues(ContractSamples.map('ws/game/action_reply_refused'), {
          'status': 409,
          'body': withValues(ContractSamples.map('http/game/vote_stale'), {
            'newest': newest,
          }),
        }),
      );
      settle();
      expect(s.posts('/vote/'), 1);
      expect(s.lastBody('/vote/')['asked'], newest + 1);
      expect(s.game.settledMe.myVote, MyVote.local(29, locked: true));
    });
  });

  test('the stage ending cancels the pending socket fallback', () {
    play(() {
      unawaited(s.notifier.lockVote(29));
      settle();
      s
        ..answerMe(recordedMe('me_results'))
        ..answerResults();
      unawaited(s.notifier.refresh());
      time.elapse(timing.doubtAfter * 2);
      expect(s.game.server.phase, GamePhase.results);
      expect(s.posts('/vote/'), 0);
      expect(playerRequestsOut.value, 0);
    });
  });

  test('a late reply cannot match a new notifier on the same socket', () {
    play(() {
      s.container.listen(gameWebSocketProvider(s.gameId), (_, _) {});
      unawaited(s.notifier.lockVote(29));
      settle();
      final old = wire;
      s.container.invalidate(liveGameProvider(s.gameId));
      unawaited(s.load());
      settle();
      expect(wire, same(old));
      offer();
      unawaited(s.notifier.lockVote(29));
      settle();
      expect(command(1)['id'], isNot(command()['id']));
      reply('refused', 1);
      reply('vote', 2);
      settle();
      expect(s.game.settledMe.myVote, MyVote.local(29, locked: true));
      expect(s.posts('/vote/'), 0);
    });
  });

  test('a lock skips a missing pick reply and ignores a late refusal', () {
    play(() {
      unawaited(s.notifier.pickVote(30));
      settle();
      unawaited(s.notifier.lockVote(29));
      settle();
      expect(wire.sentMessages, hasLength(2));
      expect((command(1)['body'] as Map)['lock'], true);
      reply('vote', 2);
      reply('refused', 1);
      time.elapse(timing.doubtAfter * 2);
      expect(s.game.settledMe.myVote, MyVote.local(29, locked: true));
      expect(s.posts('/vote/'), 0);
    });
  });

  test('a new connection must offer actions for itself', () {
    play(() {
      s.container.read(gameWebSocketProvider(s.gameId))!.networkReturned();
      settle();
      s.answerPost('/vote/', 'game/vote_locked');
      unawaited(s.notifier.lockVote(29));
      settle();
      expect(wire.sentMessages, isEmpty);
      expect(s.posts('/vote/'), 1);
    });
  });

  test('a tap of the previous player cannot fall back as another', () {
    play(() {
      unawaited(s.notifier.lockVote(29));
      settle();
      s.signIn(999);
      time.elapse(timing.doubtAfter * 2);
      expect(s.posts('/vote/'), 0);
      expect(wire.sentMessages, hasLength(1));
    });
  });

  test('disposing a notifier releases pending socket requests', () {
    play(() {
      unawaited(s.notifier.lockVote(29));
      settle();
      expect(playerRequestsOut.value, 1);
    });
  });
}

/// These cases exercise missing command replies on a living socket.
/// Silent connections have their own tests in vote_probe_test.
class _AnswerProbes extends MockWebSocketChannel {
  _AnswerProbes({required super.acceptsSends});

  @override
  void send(dynamic data) {
    if (data == '{"type":"ping"}') {
      scheduleMicrotask(() => addOffContractEvent('{"type":"pong"}'));
      return;
    }
    super.send(data);
  }
}
