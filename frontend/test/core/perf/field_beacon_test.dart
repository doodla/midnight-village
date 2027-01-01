import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/perf/field_beacon.dart';
import 'package:midnight_village/core/perf/field_recorder.dart';
import 'package:midnight_village/core/perf/perf_records.dart';
import 'package:midnight_village/core/perf/perf.dart';
import 'package:midnight_village/core/websocket/websocket_channel.dart';
import 'package:midnight_village/design_system/perf/field_start.dart';

import 'perf_kit.dart';

double _now(WidgetTester tester) =>
    tester.binding.clock.now().microsecondsSinceEpoch / 1000;

/// A recorder on the test's clock, with one request answered just now.
Future<FieldRecorder> _asked(WidgetTester tester) async {
  final recorder = FieldRecorder(
    now: () => _now(tester),
    controlAt: (_, _) => null,
  );
  final mark = recorder.httpQueued()!;
  mark.left(RequestOptions(path: gameMe(0)));
  mark.arrived(200, const {});
  await mark.watch(Future.value(null));
  return recorder;
}

FieldBeacon _beacon(FieldRecorder recorder, List<String> sent) => FieldBeacon(
  recorder: recorder,
  commit: 'faf62a1',
  send: (s) {
    sent.add(s);
    return true;
  },
);

const _second = Duration(seconds: 1);

void main() {
  testWidgets('at the end board it sends once the phone has been at rest a '
      'second, not in the frame that shows it, then forgets what it sent', (
    tester,
  ) async {
    final sent = <String>[];
    final recorder = await _asked(tester);
    final beacon = _beacon(recorder, sent);

    beacon.screenShown('vote');
    await tester.pump(_second * 3);
    expect(sent, isEmpty, reason: 'only the end board sends');

    beacon.screenShown(FieldBeacon.endBoard);
    expect(sent, isEmpty, reason: 'never as it is shown');
    await tester.pump(_second);
    expect(sent, hasLength(1));
    expect(jsonDecode(sent.single), containsPair('end', 'end_board'));
    expect(recorder.requests, isEmpty, reason: 'what was sent is forgotten');

    beacon.hidden();
    expect(sent, hasLength(1), reason: 'nothing new: nothing sent');
  });

  testWidgets('while someone touches the end board (Play again, a socket '
      'message) it waits, a second at a time, and sends once all is quiet', (
    tester,
  ) async {
    final sent = <String>[];
    final recorder = await _asked(tester);
    final beacon = _beacon(recorder, sent);

    beacon.screenShown(FieldBeacon.endBoard);
    await tester.pump(const Duration(milliseconds: 900));
    recorder.socketMessage('/ws/game/1/', '{"type":"progress"}');
    await tester.pump(_second);
    expect(sent, isEmpty, reason: 'busy a moment ago');
    await tester.pump(_second);
    expect(sent, hasLength(1));
  });

  testWidgets('a quick exit from results still reports after the tap', (
    tester,
  ) async {
    final sent = <String>[];
    final recorder = await _asked(tester);
    final beacon = _beacon(recorder, sent);

    beacon.screenShown(FieldBeacon.endBoard);
    await tester.pump(const Duration(milliseconds: 500));
    beacon.screenShown('table');
    expect(sent, isEmpty, reason: 'leaving the board must stay cheap');
    await tester.pump(_second * 3);
    expect(jsonDecode(sent.single), containsPair('end', 'end_board'));
    expect(recorder.requests, isEmpty);
  });

  testWidgets('a result immediately followed by tab close wins over an '
      'offline event and saves once before timers run', (tester) async {
    final sent = <String>[];
    final recorder = await _asked(tester);
    final beacon = _beacon(recorder, sent);
    recorder.screenChanged = beacon.screenShown;
    beacon.offline();
    recorder.screen(FieldBeacon.endBoard);
    beacon.offline();
    recorder.screen('table');
    expect(sent, isEmpty);
    beacon.hidden();
    expect(jsonDecode(sent.single), containsPair('end', 'end_board'));
    beacon.hidden();
    beacon.retry();
    await tester.pump(_second * 2);
    expect(sent, hasLength(1));
  });

  testWidgets(
    'a game socket drop checkpoints a vote even if the browser stays online',
    (tester) async {
      final sent = <String>[];
      final (beacon, stop) = startQuietField(
        now: () => _now(tester),
        send: (s) {
          sent.add(s);
          return true;
        },
      );
      try {
        beacon.recorder.voteRoute(VoteRoute.socket, lock: true);
        beacon.recorder.socketState(
          '/ws/game/1/',
          WebSocketConnectionState.disconnected,
        );
        expect(sent, isEmpty);
        await tester.pump(_second);
        expect(jsonDecode(sent.single), containsPair('end', 'disconnect'));
        expect(jsonDecode(sent.single)['socket']['dropped'], 1);
      } finally {
        stop();
      }
    },
  );

  testWidgets('idle socket drops wait for hide and are bundled once', (
    tester,
  ) async {
    final sent = <String>[];
    final recorder = FieldRecorder(
      now: () => _now(tester),
      controlAt: (_, _) => null,
    );
    final beacon = _beacon(recorder, sent);
    recorder.disconnected = beacon.offline;
    for (var i = 0; i < 2; i++) {
      recorder.socketState(
        '/ws/game/1/',
        WebSocketConnectionState.disconnected,
      );
      await tester.pump(_second);
      expect(sent, isEmpty);
    }
    beacon.hidden();
    beacon.hidden();
    expect(jsonDecode(sent.single)['socket']['dropped'], 2);
  });

  testWidgets('an offline vote gets a quiet capture without waiting for '
      'a tab switch', (tester) async {
    final sent = <String>[];
    final recorder = await _asked(tester)
      ..voteRoute(VoteRoute.socket, lock: true);
    final beacon = _beacon(recorder, sent);
    beacon.offline();
    await tester.pump(const Duration(milliseconds: 400));
    recorder.socketMessage('/ws/game/1/', '{"type":"progress"}');
    beacon.offline();
    await tester.pump(_second);
    expect(sent, isEmpty);
    await tester.pump(_second);
    expect(jsonDecode(sent.single), containsPair('end', 'disconnect'));
    beacon.hidden();
    expect(sent, hasLength(1));
  });

  testWidgets('a full queue retries a completed game on resume, once, '
      'even after leaving results', (tester) async {
    final recorder = await _asked(tester);
    final attempts = <String>[];
    final beacon = FieldBeacon(
      recorder: recorder,
      commit: 'faf62a1',
      send: (summary) {
        attempts.add(summary);
        return attempts.length > 1;
      },
    );
    beacon.screenShown(FieldBeacon.endBoard);
    await tester.pump(_second * 5);
    expect(attempts, hasLength(1));
    expect(recorder.requests, hasLength(1));
    beacon.screenShown('table');
    beacon.retry();
    beacon.retry();
    expect(attempts, hasLength(1));
    await tester.pump(_second);
    expect(attempts, [attempts.first, attempts.first]);
    expect(jsonDecode(attempts.last), containsPair('end', 'end_board'));
    expect(recorder.requests, isEmpty);
    beacon.retry();
    await tester.pump(_second);
    expect(attempts, hasLength(2));
  });

  testWidgets('teardown cancels queued captures', (tester) async {
    final sent = <String>[];
    final beacon = _beacon(await _asked(tester), sent);
    beacon.screenShown(FieldBeacon.endBoard);
    beacon.dispose();
    beacon.retry();
    await tester.pump(_second * 2);
    expect(sent, isEmpty);
  });

  test('a late WebSocket vote or recovered tap survives an earlier report '
      'even without another HTTP request', () async {
    final recorder = await recorderWithRequests(pollThenEvent);
    final sent = <String>[];
    final beacon = _beacon(recorder, sent);
    beacon.hidden();
    recorder.voteRoute(VoteRoute.accepted, lock: true);
    beacon.hidden();
    expect((jsonDecode(sent.last) as Map)['vote_transport'], {
      'lock': {'accepted': 1},
    });
    recorder.tapLost(PlayerTap.vote);
    beacon.hidden();
    expect((jsonDecode(sent.last) as Map)['lost_taps'], {
      'vote': {'lost': 1},
    });
    recorder.tapLanded(PlayerTap.vote);
    beacon.hidden();
    expect((jsonDecode(sent.last) as Map)['lost_taps'], {
      'vote': {'landed': 1},
    });
    beacon.hidden();
    expect(sent, hasLength(4));
  });

  test('a missing browser capability cannot block the whole summary', () async {
    final sent = <String>[];
    final recorder = await recorderWithRequests(pollThenEvent);
    FieldBeacon(
      recorder: recorder,
      commit: 'faf62a1',
      environment: () => throw StateError('blocked'),
      send: (s) {
        sent.add(s);
        return true;
      },
    ).hidden();
    expect(jsonDecode(sent.single), containsPair('end', 'hidden'));
  });

  test('reads what the phone says about itself once, with the first '
      'summary, never before', () async {
    var reads = 0;
    final sent = <String>[];
    final recorder = await recorderWithRequests(pollThenEvent);
    final beacon = FieldBeacon(
      recorder: recorder,
      commit: 'faf62a1',
      send: (s) {
        sent.add(s);
        return true;
      },
      environment: () {
        reads++;
        return {'renderer': 'canvaskit'};
      },
    );
    beacon.hidden();
    expect(reads, 1);
    expect(beacon.flush('hidden'), isFalse, reason: 'nothing new');
    expect(reads, 1, reason: 'nothing to send: nothing read');
    expect((jsonDecode(sent.single) as Map)['env'], {'renderer': 'canvaskit'});
  });

  test(
    'after each summary the browser forgets its records of requests',
    () async {
      var cleared = 0;
      final recorder = await recorderWithRequests(pollThenEvent);
      FieldBeacon(
        recorder: recorder,
        commit: 'faf62a1',
        send: (_) => true,
        sent: () => cleared++,
      ).hidden();
      expect(cleared, 1);
    },
  );

  test('the recorder tells it every new screen, once', () {
    final shown = <String>[];
    final recorder = FieldRecorder(now: () => 0, controlAt: (_, _) => null)
      ..screenChanged = shown.add;
    recorder.screen('vote');
    recorder.screen('vote');
    recorder.screen(FieldBeacon.endBoard);
    expect(shown, ['vote', FieldBeacon.endBoard]);
  });

  test('a tab hidden while nothing but polls went out sends nothing: they '
      'go with the next summary', () async {
    final sent = <String>[];
    final recorder = await recorderWithRequests([
      (gap: 0, round: 100, total: 50, connect: 10),
      (gap: 5000, round: 100, total: 50, connect: 10),
    ]);
    expect(recorder.requests.every((q) => q.isPoll), isTrue);
    _beacon(recorder, sent).hidden();
    expect(sent, isEmpty);
    expect(recorder.requests, hasLength(2), reason: 'kept for the next');
  });

  test('a request still out as the phone locks counts in the next summary, '
      'once it has failed', () async {
    final sent = <String>[];
    final recorder = await recorderWithRequests(pollThenEvent);
    final beacon = _beacon(recorder, sent);
    final options = RequestOptions(method: 'POST', path: gameMe(0));
    final lost = Completer<void>();
    final mark = recorder.httpQueued()!..left(options);
    final watched = mark.watch(lost.future).then((_) {}, onError: (_) {});

    beacon.hidden();
    beacon.hidden();
    expect(sent, hasLength(1), reason: 'nothing ended since');
    expect(jsonDecode(sent.single), isNot(contains('failed')));

    lost.completeError(
      DioException(
        requestOptions: options,
        type: DioExceptionType.receiveTimeout,
      ),
    );
    await watched;
    beacon.hidden();

    expect((jsonDecode(sent.last) as Map)['failed'], {
      'POST ${cleanPath(gameMe(0))}': {'no_answer': 1},
    });
    expect(recorder.requests, isEmpty);
  });

  test('a tab hidden after nothing but polls sends all the same when one of '
      'them failed or a tap was lost', () async {
    const polls = [(gap: 0.0, round: 100.0, total: 50.0, connect: 10.0)];
    final sent = <String>[];
    final lost = await recorderWithRequests(polls)
      ..tapLost(PlayerTap.choose);
    _beacon(lost, sent).hidden();
    expect((jsonDecode(sent.single) as Map)['lost_taps'], {
      'choose': {'lost': 1},
    });

    // else a tap that landed after all is reported as one that never did
    final landed = await recorderWithRequests(polls)
      ..tapLanded(PlayerTap.choose);
    _beacon(landed, sent).hidden();
    expect((jsonDecode(sent.last) as Map)['lost_taps'], {
      'choose': {'landed': 1},
    });

    final failed = await recorderWithRequests(polls);
    failed.requests.single.status = 503;
    _beacon(failed, sent).hidden();
    expect(sent, hasLength(3));
  });

  test('sends what was recorded when the tab is hidden', () async {
    final sent = <String>[];
    final recorder = await recorderWithRequests(pollThenEvent);
    _beacon(recorder, sent).hidden();
    expect(jsonDecode(sent.single), containsPair('end', 'hidden'));
  });

  for (final throws in [false, true]) {
    final failure = throws ? 'an exception' : 'a full queue';
    test('pagehide can retry after $failure, once', () async {
      final recorder = await recorderWithRequests(pollThenEvent);
      final attempts = <String>[];
      var cleared = 0;
      final beacon = FieldBeacon(
        recorder: recorder,
        commit: 'faf62a1',
        send: (summary) {
          attempts.add(summary);
          if (attempts.length > 1) return true;
          if (throws) throw StateError('no beacon here');
          return false;
        },
        sent: () => cleared++,
      );
      expect(beacon.flush('hidden'), isFalse);
      expect(recorder.requests, isNotEmpty);
      expect(cleared, 0);
      expect(beacon.hidden, returnsNormally);
      expect(attempts, [attempts.first, attempts.first]);
      expect(recorder.requests, isEmpty);
      expect(cleared, 1);
      beacon.hidden();
      expect(attempts, hasLength(2));
      expect(cleared, 1);
    });
  }

  test('a test build (no commit) runs no quiet recorder at all', () {
    expect(
      quietField,
      const bool.fromEnvironment('FIELD_QUIET'),
      reason: 'only a run that asks for it (FIELD_QUIET)',
    );
  });
}
