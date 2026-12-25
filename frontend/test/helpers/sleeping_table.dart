import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/core/sleep/table_sleep.dart';
import 'package:midnight_village/core/sleep/table_sleep_provider.dart';
import 'package:midnight_village/features/game/presentation/shell/asleep_cover.dart';

import 'contract/server_json.dart';
import 'forgotten_phone.dart';
import 'live_game_setup.dart';
import 'mock_http_client.dart';
import 'outcome_samples.dart';

/// The waiting table's code.
const sleepyCode = 'K7QX4M';
const fiveHours = Duration(hours: 5);

Map<String, dynamic> _asleep(Map<String, dynamic> body, bool asleep) =>
    asleep ? {...body, 'asleep': true} : body;

/// A server that puts [ForgottenPhone]'s table to sleep, and what is asked
/// of the phone then.
extension SleepingTable on ForgottenPhone {
  TableSleep get sleep => ProviderScope.containerOf(
    tester.element(find.byType(AsleepCover)),
  ).read(tableSleepProvider);

  /// The server's bodies at the waiting table, saying whether it sleeps; the
  /// phone's player is its [host], or a guest at Bo's.
  void answerTable({bool asleep = false, bool host = true}) {
    http
      ..answer(
        'GET',
        '/me/table/',
        _asleep(serverMyTable(code: sleepyCode, isHost: host), asleep),
        offContract: asleep,
      )
      ..answer(
        'GET',
        '/lobbies/$sleepyCode/',
        _asleep(
          serverLobby(
            code: sleepyCode,
            seats: [
              (id: player, name: 'Ana'),
              (id: 2, name: 'Bo'),
              for (final (i, name) in ['Cy', 'Di', 'Ed', 'Fay'].indexed)
                (id: 3 + i, name: name),
            ],
            hostId: host ? player : 2,
            // Nine cards, as many as six players need.
            roles: const {
              'Werewolf': 2,
              'Seer': 1,
              'Robber': 1,
              'Troublemaker': 1,
              'Villager': 3,
              'Hunter': 1,
            },
          ),
          asleep,
        ),
        offContract: asleep,
      );
  }

  /// At [me]'s game.
  void answerGame(
    Map<String, dynamic> me, {
    bool asleep = false,
    bool host = true,
  }) {
    final id = me['game_id'] as String;
    http
      ..answer(
        'GET',
        '/me/table/',
        _asleep(tableOf(me), asleep),
        offContract: asleep,
      )
      ..answer(
        'GET',
        '/onuw/games/$id/me/',
        _asleep(me, asleep),
        offContract: asleep,
      )
      ..answer('GET', '/onuw/games/$id/results/', recordedResults('results'))
      ..answer(
        'GET',
        '/lobbies/${me['lobby_code']}/',
        serverLobby(
          code: me['lobby_code'] as String,
          seats: [(id: player, name: 'Ana'), (id: 2, name: 'Bo')],
          hostId: host ? player : 2,
          status: me['phase'] == 'results' ? 'finished' : 'in_game',
        ),
      );
  }

  Future<void> open({
    Future<void>? unseen,
    List<Override> overrides = const [],
  }) => start(
    client: (ref, http) => AuthenticatedClient.forTesting(
      dio: http.dio,
      now: tester.binding.clock.now,
      sleep: ref.watch(tableSleepProvider),
    ),
    overrides: [unseenUntilProvider.overrideWithValue(unseen), ...overrides],
  );

  /// The server puts the table to sleep: every line is closed, and one the
  /// app dials by itself is taken and closed again.
  void tableSleeps() {
    closesWith = (address) =>
        address.queryParameters['auto'] == '1' ? 4011 : null;
    for (final line in [...up]) {
      unawaited(line.channel.close(4011));
    }
  }

  Future<void> expectQuietFor(Duration time) async {
    final (before, had, seen) = (asked.length, lines.length, looks);
    await pass(time);
    expect(asked.skip(before), isEmpty);
    expect(lines.skip(had).map((l) => l.address), isEmpty);
    expect(looks, seen);
    expect(up, isEmpty);
    expect(wakelock.isEnabled, isFalse);
  }
}
