@Tags(['e2e'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'harness/harness_config.dart';
import 'harness/live_table.dart';
import 'harness/night_wire.dart';
import 'harness/scenario_runner.dart';
import 'harness/time_budget.dart';

void main() {
  setUpAll(HarnessConfig.setUp);

  test(
    'eight sockets: reconnect, HTTP replay, delayed vote and concurrent locks produce one reveal',
    () async {
      const seats = {
        'Ash': 'Werewolf',
        'Bay': 'Werewolf',
        'Cam': 'Seer',
        'Dee': 'Mason',
        'Eli': 'Mason',
        'Fox': 'Villager',
        'Grace': 'Villager',
        'Hal': 'Villager',
      };
      final t = await LiveTable.open(
        playerNames: seats.keys.toList(),
        roleCounts: const {
          'Werewolf': 2,
          'Seer': 1,
          'Mason': 2,
          'Villager': 3,
          'Robber': 1,
          'Troublemaker': 1,
          'Insomniac': 1,
        },
        playerRolesByName: seats,
        centerCards: const ['Robber', 'Troublemaker', 'Insomniac'],
        timerSettings: const {...fastTimers, 'card_look_seconds': 0},
      );
      addTearDown(t.closeAll);
      final players = t.table.players;
      Future<PlayerWire> connect(int i) async {
        final wire = await PlayerWire.actions(t.client, t.gameId, players[i]);
        addTearDown(wire.close);
        return wire;
      }

      final wires = await Future.wait([
        for (var i = 0; i < players.length; i++) connect(i),
      ]);
      final seer = players.indexOf(t.player('Cam'));
      final me = await t.me(players[seer]);
      final choice = await wires[seer].command(1, 'action', {
        'action_type': 'choose',
        'stage': me['stage'],
        'chosen': me['action_prompt']['chosen'],
        'picks': [
          {'player_id': players.first.userId},
        ],
      });
      expect(choice['status'], 200);
      expect(choice['body']['night_results'], isNotEmpty);
      final talk = (await t.me(players.first))['stage'];
      final ready = await Future.wait([
        for (final w in wires)
          w.command(2, 'ready', {'stage': talk, 'ready': true, 'asked': 1}),
      ]);
      expect(ready.map((e) => e['status']), everyElement(200));
      final stage = (await t.me(players.first))['stage'];
      expect(await t.phase(), 'voting');
      final first = players.first;
      final target = players[1].userId;
      Map<String, dynamic> vote(int id, int asked) => {
        'stage': stage,
        'target_player_id': id,
        'lock': true,
        'asked': asked,
      };
      final old = vote(players[2].userId, 2);
      expect((await wires.first.command(3, 'vote', old))['status'], 200);
      await wires.first.close();
      wires[0] = await connect(0);
      final newer = vote(target, 3);
      // Either transport can reach the row lock first. Both must confirm the same vote.
      final copy = wires.first.command(4, 'vote', newer);
      final http = await t.client.post(
        '/onuw/games/${t.gameId}/vote/',
        token: first.accessToken,
        data: newer,
      );
      expect((await copy)['body'], http);
      expect(http['locked'], isTrue);
      final late = await wires.first.command(5, 'vote', old);
      expect(late['status'], 409);
      expect(late['body']['code'], 'stale_request');
      expect((await t.me(first))['my_vote']['target_player_id'], target);
      final expected = {
        for (final p in players)
          '${p.userId}': p == first ? target : first.userId,
      };
      final locks = await Future.wait([
        for (final w in wires.skip(1))
          w.command(6, 'vote', vote(first.userId, 4)),
      ]);
      expect(locks.map((e) => e['status']), everyElement(200));
      for (final w in wires) {
        await w.waitForEvent('game_results', timeout: eventTimeout);
        expect(w.ofType('vote_reveal').single['votes'], expected);
        expect(w.ofType('game_results').single['data']['eliminated_players'], [
          first.userId,
        ]);
        expect(
          w.ofType('action_reply').where((e) => e['id'] == 1),
          w == wires[seer] ? hasLength(1) : isEmpty,
        );
      }
      expect((await wires.first.command(7, 'vote', newer))['status'], 409);
      final oracle = await t.oracleJson();
      expect(oracle['votes'], expected);
      expect(oracle['phase'], 'results');
    },
  );
}
