import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/config/env.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/features/game/presentation/game_socket.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_websocket.dart';

void main() {
  if (!Env.gameSocketActions) return;

  late LiveGameSetup phone;
  late List<MockWebSocketChannel> channels;
  late FakeAsync time;
  void wait(int ms) => time.elapse(Duration(milliseconds: ms));
  void offer() =>
      channels.last.addServerEvent(ContractSamples.map('ws/game/actions'));

  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    addTearDown(binding.reset);
    ReconnectingWebSocket.forgetTheBeat();
  });

  void play(
    void Function() body, {
    String me = 'me_voting_unpicked',
    Future<void>? reopen,
  }) {
    fakeAsync((clock) {
      time = clock;
      channels = [];
      phone = LiveGameSetup.create(
        recordedMe(me),
        timing: const HealTiming(),
        channels: (_) {
          final wire = MockWebSocketChannel(
            acceptsSends: true,
            opens: channels.isEmpty ? null : reopen,
          );
          channels.add(wire);
          return wire;
        },
      );
      unawaited(phone.load());
      wait(0);
      body();
      phone.dispose();
      wait(0);
    });
  }

  const ping = '{"type":"ping"}';
  const pong = '{"type":"pong"}';

  void chatter(MockWebSocketChannel wire, int frames) {
    for (var i = 0; i < frames; i++) {
      wait(200);
      wire.addServerEvent(
        GameEvents.playerPresence(playerId: 29, connected: i.isOdd),
      );
    }
  }

  void missingLock() {
    phone.answerPost('/vote/', 'game/vote_locked');
    unawaited(phone.notifier.lockVote(29));
    wait(249);
    expect(phone.posts('/vote/'), 0);
    wait(1);
    expect(phone.posts('/vote/'), 1);
    phone.answerMe(recordedMe('me_voting_locked'));
  }

  test('peer chatter cannot hide a lost sender after HTTP lands', () {
    play(() {
      offer();
      final wire = channels.single;
      missingLock();
      expect(wire.sentMessages, hasLength(2));
      expect(wire.sentMessages.last, ping);
      chatter(wire, 4);
      wire.addOffContractEvent('{"type":"pong","unrelated":true}');
      wait(99);
      expect(wire.isClosed, isFalse);
      wait(1);
      expect(wire.isClosed, isTrue);
      expect(channels, hasLength(2));
      expect(phone.posts('/vote/'), 1);
      expect(channels.last.sentMessages, isEmpty);
    });
  });

  test('a private answer before fallback adds no ping or POST', () {
    play(() {
      offer();
      final wire = channels.single;
      unawaited(phone.notifier.lockVote(29));
      wait(240);
      wire.addServerEvent(ContractSamples.map('ws/game/action_reply_vote'));
      chatter(wire, 8);
      expect(phone.posts('/vote/'), 0);
      expect(wire.sentMessages, hasLength(1));
      expect(channels, hasLength(1));
    });
  });

  test('a slow matching reply after HTTP still proves the sender', () {
    play(() {
      offer();
      final wire = channels.single;
      missingLock();
      chatter(wire, 3);
      wait(130); // 980 ms after the send, 730 ms into the check
      wire.addServerEvent(ContractSamples.map('ws/game/action_reply_vote'));
      chatter(wire, 4);
      expect(wire.isClosed, isFalse);
      expect(channels, hasLength(1));
      expect(phone.posts('/vote/'), 1);
      expect(wire.sentMessages, hasLength(2));
    });
  });

  test('older and unknown private ids cannot save a missing lock', () {
    play(() {
      offer();
      final wire = channels.single;
      unawaited(phone.notifier.pickVote(29)); // id 1
      wait(0);
      missingLock(); // id 2
      wire.addServerEvent(ContractSamples.map('ws/game/action_reply_refused'));
      wire.addServerEvent({
        ...ContractSamples.map('ws/game/action_reply_vote'),
        'id': 3,
      });
      wire.addOffContractEvent({
        ...ContractSamples.map('ws/game/action_reply_vote'),
        'id': 2,
        'status': 'bad',
      });
      chatter(wire, 4);
      wait(100);
      expect(wire.isClosed, isTrue);
      expect(phone.posts('/vote/'), 1);
    });
  });

  void missingPick() {
    phone.answerPost('/vote/', 'game/vote_repicked');
    unawaited(phone.notifier.pickVote(29));
    wait(450);
    expect(channels.single.sentMessages.last, ping);
  }

  test('a newer vote with a private answer proves the sender', () {
    play(() {
      offer();
      final wire = channels.single;
      missingPick();
      unawaited(phone.notifier.lockVote(29));
      wait(150);
      wire.addServerEvent({
        ...ContractSamples.map('ws/game/action_reply_vote'),
        'id': 2,
      });
      chatter(wire, 5);
      expect(channels, hasLength(1));
      expect(phone.posts('/vote/'), 1, reason: 'only the pick');
    });
  });

  void overlapping() {
    missingPick(); // 450 ms, first ping
    wait(50);
    phone.answerPost('/vote/', 'game/vote_locked');
    unawaited(phone.notifier.lockVote(29));
    wait(250); // 750 ms, second HTTP fallback
    expect(phone.posts('/vote/'), 2);
    phone.answerMe(recordedMe('me_voting_locked'));
  }

  test('a second missing vote cannot postpone an unanswered probe', () {
    play(() {
      offer();
      final wire = channels.single;
      overlapping();
      chatter(wire, 2);
      expect(wire.sentMessages.where((s) => s == ping), hasLength(1));
      wait(199);
      expect(wire.isClosed, isFalse);
      wait(1);
      expect(wire.isClosed, isTrue);
    });
  });

  for (final fresh in [false, true]) {
    test('late pick pong triggers a fresh check for the lock ($fresh)', () {
      play(() {
        offer();
        final wire = channels.single;
        overlapping();
        wait(50);
        wire.addOffContractEvent(pong); // 800 ms, reply to the pick's ping
        expect(wire.sentMessages.where((s) => s == ping), hasLength(2));
        if (fresh) wire.addOffContractEvent(pong);
        chatter(wire, 4);
        wait(99);
        expect(wire.isClosed, isFalse);
        wait(1);
        expect(wire.isClosed, !fresh);
        expect(channels, hasLength(fresh ? 1 : 2));
        expect(phone.posts('/vote/'), 2);
      });
    });
  }

  for (final fresh in [false, true]) {
    test('an old quiet pong cannot stand in for a fresh one ($fresh)', () {
      play(() {
        offer();
        final wire = channels.single;
        wait(500);
        expect(wire.sentMessages, [ping]);
        wire.addServerEvent(GameEvents.beat());
        missingLock();
        expect(wire.sentMessages.where((s) => s == ping), hasLength(2));
        wire.addOffContractEvent(pong); // reply to the earlier quiet probe
        if (fresh) wire.addOffContractEvent(pong);
        chatter(wire, 5);
        expect(wire.isClosed, !fresh);
        expect(channels, hasLength(fresh ? 1 : 2));
      });
    });
  }

  for (final fresh in [false, true]) {
    test('active quiet check predates a missing vote ($fresh)', () {
      play(() {
        offer();
        final wire = channels.single;
        wait(500);
        expect(wire.sentMessages, [ping]);
        missingLock();
        // The first probe is still active when HTTP starts.
        expect(wire.sentMessages.where((s) => s == ping), hasLength(1));
        wait(50);
        wire.addOffContractEvent(pong);
        expect(wire.sentMessages.where((s) => s == ping), hasLength(2));
        if (fresh) wire.addOffContractEvent(pong);
        chatter(wire, 4);
        wait(99);
        expect(wire.isClosed, isFalse);
        wait(1);
        expect(wire.isClosed, !fresh);
        expect(channels, hasLength(fresh ? 1 : 2));
        expect(phone.posts('/vote/'), 1);
      });
    });
  }

  test('an unsolicited pong cannot postpone a quiet probe', () {
    play(() {
      offer();
      final wire = channels.single;
      wait(499);
      wire.addOffContractEvent(pong);
      wait(1);
      expect(wire.sentMessages, [ping]);
    });
  });

  test('hiding the app cancels the sender deadline', () {
    play(() {
      offer();
      final wire = channels.single;
      missingLock();
      phone.container.read(gameWebSocketProvider(phone.gameId))!.pause();
      wait(3000);
      expect(wire.isClosed, isFalse);
      expect(wire.sentMessages, hasLength(2));
    });
  });

  test('leaving the ballot cancels the outstanding sender check', () {
    play(() {
      offer();
      final wire = channels.single;
      missingLock();
      final end = recordedMe('me_results');
      phone.answerResults();
      phone.answerMe(end);
      wire.addServerEvent(GameEvents.ownView(end));
      wait(3000);
      expect(wire.isClosed, isFalse);
      expect(wire.sentMessages, hasLength(2));
    });
  });

  test('an expired action token stops ballot probes on the live socket', () {
    play(() {
      final wire = channels.single;
      offer();
      phone.answerPost('/vote/', 'game/vote_locked');
      unawaited(phone.notifier.lockVote(29));
      wait(0);
      wire.addOffContractEvent({
        ...ContractSamples.map('ws/game/action_reply_refused'),
        'status': 401,
      });
      wait(1500);
      expect(phone.posts('/vote/'), 1);
      expect(wire.sentMessages, hasLength(1), reason: 'only the vote');
      expect(channels, hasLength(1));
    });
  });

  test('a hanging reconnect reads once, then catches up after opening', () {
    final opening = Completer<void>.sync();
    play(() {
      final before = phone.meFetches;
      unawaited(channels.single.close());
      wait(299);
      expect(channels, hasLength(2));
      expect(phone.meFetches, before);
      wait(1);
      expect(phone.meFetches, before + 1);
      wait(2000);
      expect(phone.meFetches, before + 1);
      opening.complete();
      wait(0);
      expect(phone.meFetches, before + 2);
    }, reopen: opening.future);
  });

  test(
    'silence while voting replaces the socket within 1.5 seconds and reads once',
    () {
      play(() {
        final first = channels.single;
        wait(2000);
        expect(first.sentMessages, isEmpty, reason: 'no offer');
        offer();
        final before = phone.meFetches;
        wait(499);
        expect(first.sentMessages, isEmpty);
        wait(1);
        expect(first.sentMessages, ['{"type":"ping"}']);
        wait(899);
        expect(first.isClosed, isFalse);
        wait(1);
        expect(channels, hasLength(2));
        expect(first.isClosed, isTrue);
        expect(phone.meFetches, before + 1);
        wait(2000);
        expect(
          channels.last.sentMessages,
          isEmpty,
          reason: 'new connection needs its own offer',
        );
        offer();
        wait(500);
        expect(channels.last.sentMessages, hasLength(1));
      });
    },
  );

  test(
    'pongs never reach the game and intervening frames defer the next ping',
    () {
      play(() {
        final wire = channels.single;
        final heard = <dynamic>[];
        phone.container
            .read(gameWebSocketProvider(phone.gameId))!
            .stream
            .listen(heard.add);
        offer();
        wait(450);
        offer();
        wait(499);
        expect(wire.sentMessages, isEmpty);
        wait(1);
        final before = phone.meFetches;
        for (var i = 0; i < 5; i++) {
          wait(700);
          wire.addOffContractEvent('{"type": "pong"}');
          wait(500);
        }
        expect(heard, hasLength(2), reason: 'only the offers');
        expect(wire.sentMessages, hasLength(6));
        expect(phone.meFetches, before);
        expect(channels, hasLength(1));
      });
    },
  );

  test('the probe follows the ballot only, including app visibility', () {
    play(() {
      final wire = channels.single;
      offer();
      wait(2000);
      expect(wire.sentMessages, isEmpty);
      final vote = recordedMe('me_voting_unpicked');
      phone.answerMe(vote);
      wire.addServerEvent(GameEvents.ownView(vote));
      wait(500);
      expect(wire.sentMessages, hasLength(1));
      final ws = phone.container.read(gameWebSocketProvider(phone.gameId))!;
      ws.pause();
      wait(10000);
      expect(channels, hasLength(1));
      expect(wire.sentMessages, hasLength(1));
      ws.verify();
      wait(500);
      expect(wire.sentMessages, hasLength(2));
      final end = recordedMe('me_results');
      phone.answerResults();
      phone.answerMe(end);
      wire.addServerEvent(GameEvents.ownView(end));
      wait(3000);
      expect(channels, hasLength(1));
      expect(wire.sentMessages, hasLength(2));
    }, me: 'me_talk_ready');
  });
}
