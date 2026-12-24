import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/stream_replay.dart';

/// A browser on another host than the server's asks it for permission before
/// the first tap on each address, and every game has new addresses. So the
/// phone asks ahead, and the tap makes one trip (`AuthenticatedClient.askAhead`,
/// `GameService.askAhead`).
void main() {
  const stream = 'ws_stream/six_seats';

  Future<Map<String, Map<String, int>>> asked(
    String seat, {
    bool browserAsksFirst = true,
  }) async {
    final replay = SeatReplay.of(
      stream,
      seat,
      browserAsksFirst: browserAsksFirst,
    );
    await replay.run();
    return replay.asked;
  }

  final seats = ContractSamples.stream(stream).keys.toList();

  for (final seat in seats) {
    test('$seat: every ready, choose and vote goes to an address asked for '
        'at an earlier moment', () async {
      final ahead = <String>{};
      final cold = <String>[];
      var taps = 0;
      for (final MapEntry(key: moment, value: requests) in (await asked(
        seat,
      )).entries) {
        for (final request in requests.keys) {
          final [method, address] = request.split(' ');
          if (method != 'POST') continue;
          if (!['ready', 'action', 'vote'].contains(address)) continue;
          taps++;
          if (!ahead.contains(address)) cold.add('$moment: $request');
        }
        // The browser remembers from an asking, and from the tap itself.
        ahead.addAll([
          for (final request in requests.keys)
            if (!request.startsWith('GET')) request.split(' ').last,
        ]);
      }
      expect(taps, greaterThan(3));
      expect(cold, isEmpty, reason: 'these taps make two trips');
    });
  }

  test('every seat asks the same, at the same moments, each address once: '
      'nothing about a role', () async {
    for (final seat in seats) {
      final options = {
        for (final MapEntry(key: moment, value: requests) in (await asked(
          seat,
        )).entries)
          if (requests.keys.any((r) => r.startsWith('OPTIONS ')))
            moment: {
              for (final MapEntry(key: request, value: n) in requests.entries)
                if (request.startsWith('OPTIONS ')) request: n,
            },
      };
      expect(options, {
        'open': {'OPTIONS ready': 1, 'OPTIONS action': 1},
        'night -> talk': {'OPTIONS vote': 1},
      }, reason: seat);
    }
  });

  test('where no browser asks, nothing is asked ahead', () async {
    final requests = [
      for (final moment in (await asked(
        seats.first,
        browserAsksFirst: false,
      )).values)
        ...moment.keys,
    ];
    expect(requests.where((r) => r.startsWith('OPTIONS')), isEmpty);
  });

  test('an asking that fails shows nothing, and the next view asks '
      'again', () async {
    final me = recordedMe('me_look_stage');
    final s = LiveGameSetup.create(me, browserAsksFirst: true);
    addTearDown(s.dispose);
    final ready = '/onuw/games/${s.gameId}/ready/';
    s.http.answer('OPTIONS', ready, 'Server Error', status: 503);
    int asked() => s.http.requests
        .where((r) => r.method == 'OPTIONS' && r.path == ready)
        .length;

    await s.load();
    await s.settle();
    expect(asked(), 1);
    expect(s.game.fetchFailing, isFalse);

    await s.notifier.refresh();
    await s.settle();
    expect(asked(), 2);
    expect(s.game.fetchFailing, isFalse);
  });
}
