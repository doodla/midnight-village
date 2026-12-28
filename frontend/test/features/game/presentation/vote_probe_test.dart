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
