import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/game/domain/game_event.dart';
import 'package:midnight_village/features/game/domain/stage_progress.dart';
import 'package:midnight_village/features/game/presentation/game_socket.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';
import 'package:midnight_village/features/game/presentation/table_screen.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';
import 'package:midnight_village/features/lobby/presentation/where_am_i_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/from_sample.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/mock_websocket.dart';
import '../../../helpers/stream_replay.dart';

// The server sends a batch of socket messages once more when a send to Redis
// was cut off (`_deliver_twice`, backend/apps/core/effects.py), so a phone may
// hear all of it twice in a row. It then shows what it shows after hearing it
// once: the same states in the same order, the same screens, nothing sent
// again, no read still out, no error. A repeat may cost one more of a read.
//
// Every recorded event (`contract_samples/ws/`) is heard from every starting
// state below: a new recording is covered without being listed here.

typedef Json = Map<String, dynamic>;

/// How often a batch is heard, and whether what the first set off has landed
/// before the second.
enum Hearing { once, atOnce, afterItLanded }

/// What a phone showed and asked, for one hearing.
class Heard {
  /// Every state shown, in order (neighbours differ).
  final shown = <Object?>[];
  final screens = <TableScreen>[];

  /// What is wrong at rest: a read still out, an error shown.
  final faults = <String>[];
  Map<String, int> asked = {};

  void show(Object? held) {
    final state = _shown(held);
    if (shown.isEmpty || shown.last != state) shown.add(state);
  }

  void screen(AsyncValue<TableScreen> next) {
    if (next.value case final now? when screens.lastOrNull != now) {
      screens.add(now);
    }
  }

  void atRest(String what, AsyncValue<Object?> value) {
    if (value.isLoading) faults.add('$what: a read is still out');
    if (value.hasError) faults.add('$what: ${value.error}');
  }
}

/// [held] as the screens show it: without what only the phone counts (which
/// of its reads settles a tap), a table's settings compared to the bottom.
Object? _shown(Object? held) => switch (held) {
  LiveGame(:final outbox) => held.copyWith(
    outbox: OutboxLane.values.fold<Outbox>(Outbox.empty, (box, lane) {
      final current = outbox.current(lane)?.copyWith(confirmAfter: 0);
      final queued = outbox.queued(lane)?.copyWith(confirmAfter: 0);
      final withCurrent = current == null ? box : box.withCurrent(current);
      return queued == null ? withCurrent : withCurrent.withQueued(queued);
    }),
  ),
  final LobbyState lobby => (
    lobby.copyWith(table: TableSettings.none),
    jsonEncode(lobby.table.raw),
  ),
  _ => held,
};

Map<String, int> _counts(MockHttpClient http) {
  final counts = <String, int>{};
  for (final r in http.requests) {
    counts.update('${r.method} ${r.path}', (n) => n + 1, ifAbsent: () => 1);
  }
  return counts;
}

Future<void> _settle() async {
  for (var i = 0; i < 16; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<void> _hear(
  MockWebSocketChannel ws,
  List<Json> batch,
  Hearing hearing,
) async {
  for (var time = 0; time < (hearing == Hearing.once ? 1 : 2); time++) {
    for (final event in batch) {
      ws.addServerEvent(jsonEncode(event));
    }
    if (hearing != Hearing.atOnce) await _settle();
  }
  await _settle();
}

List<String> _differences(String at, Heard once, Heard twice) => [
  for (final fault in once.faults) '$at, heard once: $fault',
  for (final fault in twice.faults) '$at: $fault',
  if (once.shown.last != twice.shown.last)
    '$at: ends on another state'
  else if (!_same(once.shown, twice.shown))
    '$at: other states on the way (${twice.shown.length}, '
        'once ${once.shown.length})',
  if (!_same(once.screens, twice.screens))
    '$at: screens ${twice.screens}, not ${once.screens}',
  for (final request in {...once.asked.keys, ...twice.asked.keys})
    if ((twice.asked[request] ?? 0) - (once.asked[request] ?? 0) case final more
        when more < 0 || more > (request.startsWith('GET') ? 1 : 0))
      '$at: $request $more more than once',
];

bool _same(List<Object?> a, List<Object?> b) =>
    a.length == b.length && a.indexed.every((e) => e.$2 == b[e.$1]);

Map<String, Json> _events(String socket) => {
  for (final s in ContractSamples.index)
    if (s.isEvent && s.socket == socket) s.name: ContractSamples.map(s.name),
};

const _stream = 'ws_stream/six_seats';

/// Ana's seat of the recorded game: the host, and the Seer.
final _ana = ContractSamples.stream(_stream)['Ana']!;

/// Her `/me/` at each stage: look, the night's window, talk, vote, end.
final _views = <Json>[
  _ana.map((i) => i['answer']).whereType<Json>().first['body'] as Json,
  for (final item in _ana)
    if (item['event'] case {'type': 'me', 'me': final Json me}) me,
];

final _results =
    ((_ana
                    .map((i) => i['event'])
                    .whereType<Json>()
                    .firstWhere((e) => e['type'] == 'game_results')['data']
                as Map)['results']
            as Map)
        .cast<String, dynamic>();

int _place(Json me) => FromSample.gameMe(me).place;

({Json request, Json answer}) _recordedTap(String end, {int nth = 0}) {
  final at = _ana.indexed
      .where((i) => (i.$2['request'] as Json?)?['path'].endsWith(end) ?? false)
      .elementAt(nth)
      .$1;
  return (
    request: _ana[at]['request'] as Json,
    answer:
        _ana.skip(at).map((i) => i['answer']).whereType<Json>().first['body']
            as Json,
  );
}

/// Where a phone is when the batch comes.
class Start {
  const Start(
    this.name,
    this.stage, {
    this.opening = false,
    this.reading = false,
    this.untold = false,
    this.tap,
    this.nth = 0,
  });

  final String name;

  /// Index in [_views].
  final int stage;

  /// Its first `/me/` is still out.
  final bool opening;

  /// A later `/me/` is out.
  final bool reading;

  /// At the end by its own view, the results not heard yet.
  final bool untold;

  /// A tap of its own is out: the end of its path, which of them it is.
  final String? tap;
  final int nth;
}

const _starts = [
  Start('look', 0),
  Start('night', 1),
  Start('talk', 2),
  Start('vote', 3),
  Start('end', 4),
  Start('end, results not heard', 4, untold: true),
  Start('opening', 0, opening: true),
  Start('talk, a read out', 2, reading: true),
  Start('look, own ready out', 0, tap: '/ready/'),
  Start('night, own choose out', 1, tap: '/action/'),
  Start('talk, own ready out', 2, tap: '/ready/', nth: 1),
  Start('vote, own pick out', 3, tap: '/vote/'),
  Start('vote, own lock out', 3, tap: '/vote/', nth: 1),
  Start('end, own play again out', 4, tap: '/play-again/'),
];

/// The server's `/me/` for a phone at [start] once it has sent [batch].
Json _serverAfter(Start start, List<Json> batch) {
  var me = _views[start.stage];
  for (final json in batch) {
    final event = GameEvent.parse(json);
    final place = switch (event) {
      OwnViewEvent(:final me) => me.place,
      RefetchEvent(:final place) => place,
      BeatEvent(:final place?) => place,
      ProgressEvent(:final progress) => switch (progress.stage) {
        ProgressStage.look => _place(_views[0]),
        ProgressStage.talk => _place(_views[2]),
        ProgressStage.vote => _place(_views[3]),
      },
      _ => 0,
    };
    if (place > _place(me)) me = _views.firstWhere((v) => _place(v) >= place);
    me = switch (event) {
      HostEvent(:final change) => withValues(me, {'host_id': change.hostId}),
      ProgressEvent()
          when (me['progress'] as Map?)?['stage'] == json['stage'] =>
        withValues(me, {
          'progress': {...json}..remove('type'),
        }),
      _ => me,
    };
  }
  return me;
}

Future<void> _tap(LiveGameNotifier notifier, String end, Json sent) =>
    switch (end) {
      '/ready/' => notifier.setReady(sent['ready'] as bool),
      '/action/' => notifier.choose(sent['stage'] as String, [
        for (final pick in (sent['picks'] as List).cast<Json>())
          pick['player_id'] is int
              ? PlayerPick(pick['player_id'] as int)
              : CenterPick(pick['center_index'] as int),
      ]),
      '/vote/' when sent['lock'] == true => notifier.lockVote(
        sent['target_player_id'] as int?,
      ),
      '/vote/' => notifier.pickVote(sent['target_player_id'] as int?),
      _ => notifier.playAgain(),
    };

Future<Heard> _playGame(Start start, List<Json> batch, Hearing hearing) async {
  final first = _views[start.untold ? start.stage - 1 : start.stage];
  final opened = DateTime.parse(_views.first['stage_started_at'] as String);
  final setup = LiveGameSetup.create(
    first,
    clock: () => opened,
    timing: replayTiming,
  );
  setup.http.answer('GET', '/onuw/games/${setup.gameId}/results/', _results);
  final heard = Heard();
  final mePath = '/onuw/games/${setup.gameId}/me/';
  HeldReplies hold(String method, String path) =>
      setup.http.hold(method: method, path: path);

  var held = start.opening ? hold('GET', mePath) : null;
  setup.container.listen(
    tableScreenProvider,
    (_, next) => heard.screen(next),
    fireImmediately: true,
  );
  final loaded = setup.load();
  if (!start.opening) await loaded;
  setup.back();
  await _settle();
  if (start.untold) {
    setup.ws.addServerEvent(jsonEncode({'type': 'me', 'me': _views[4]}));
    await _settle();
  }
  Future<void>? tapped;
  if (start.reading) {
    held = hold('GET', mePath);
    unawaited(setup.notifier.refresh());
  }
  if (start.tap case final end?) {
    final (:request, :answer) = _recordedTap(end, nth: start.nth);
    final path = (request['path'] as String)
        .replaceAll('{game_id}', setup.gameId)
        .replaceAll('{code}', first['lobby_code'] as String);
    setup.http.answer('POST', path, answer);
    held = hold('POST', path);
    tapped = _tap(
      setup.notifier,
      end,
      (request['sent'] as Map? ?? {}).cast<String, dynamic>(),
    );
  }
  await _settle();
  expect(held?.length ?? 0, held == null ? 0 : 1, reason: start.name);

  setup.answerMe(_serverAfter(start, batch));
  setup.container.listen(liveGameProvider(setup.gameId), (_, next) {
    // Back at its table, the game behind it is not on the screen.
    final screen = setup.container.read(tableScreenProvider).value;
    if (screen == null || screen.gameId != null) heard.show(next.value);
  }, fireImmediately: true);
  await _hear(setup.ws, batch, hearing);
  if (held != null) {
    setup.http
      ..stopHolding(method: 'GET', path: mePath)
      ..stopHolding(method: 'POST', path: setup.http.requests.last.path);
    held.releaseAll();
    await tapped;
    await _settle();
  }
  heard.asked = _counts(setup.http);
  await _settle();
  if (setup.http.requests.length != heard.asked.values.fold(0, _plus)) {
    heard.faults.add('the phone goes on asking');
  }
  heard
    ..atRest('/me/', setup.container.read(liveGameProvider(setup.gameId)))
    ..atRest('/me/table/', setup.container.read(myTableProvider));
  if (setup.game.fetchFailing || setup.game.outcomeFailing) {
    heard.faults.add('a read is said to fail');
  }
  setup.dispose();
  return heard;
}

int _plus(int a, int b) => a + b;

/// [batch] from every start, once against twice. `play_again` before the
/// game's first `/me/` is in is left out: it throws, heard once already
/// (`_seatBackAtTable`, live_game_events.dart, reads a state not there yet).
Future<List<String>> _gameDifferences(List<Json> batch) async {
  final playsAgain = batch.any((e) => e['type'] == 'play_again');
  final differences = <String>[];
  for (final start in _starts.where((s) => !(s.opening && playsAgain))) {
    final once = await _playGame(start, batch, Hearing.once);
    for (final hearing in [Hearing.atOnce, Hearing.afterItLanded]) {
      final twice = await _playGame(start, batch, hearing);
      differences.addAll(
        _differences('${start.name}, ${hearing.name}', once, twice),
      );
    }
  }
  return differences;
}

/// What a seat of the whole recorded game hears twice: nothing, each event
/// right after itself, or each batch (a stage's view and the events sent with
/// it) after its last.
enum Twice { never, eachEvent, eachBatch }

Future<(Heard, Map<String, Map<String, int>>)> _playSeat(
  String seat,
  Twice twice,
) async {
  final replay = SeatReplay.of(_stream, seat);
  final heard = Heard();
  final played = replay.run();
  final setup = replay.setup;
  final opened = replay.items.indexWhere((i) => i['answer'] != null);
  // The events the replay sends, each with whether its batch goes on.
  final goesOn = [
    for (var i = opened + 1; i < replay.items.length; i++)
      if (replay.items[i]['event'] != null)
        switch (replay.items.elementAtOrNull(i + 1)?['event']) {
          {
            'type':
                'night_window' ||
                'phase_change' ||
                'vote_reveal' ||
                'game_results',
          } ||
          {'type': 'progress', 'done': 0} => true,
          _ => false,
        },
  ];
  var sent = 0;
  final batch = <dynamic>[];
  setup.ws.served = (event) {
    final more = goesOn[sent++];
    switch (twice) {
      case Twice.never:
      case Twice.eachEvent:
        setup.ws.addOffContractEvent(event);
      case Twice.eachBatch:
        batch.add(event);
        if (more) break;
        // Its last event, then the whole batch again but for that event,
        // which the socket sends next.
        [
          event,
          ...batch.take(batch.length - 1),
        ].forEach(setup.ws.addOffContractEvent);
        batch.clear();
    }
    return event;
  };
  setup.container
    ..listen(
      liveGameProvider(setup.gameId),
      (_, next) => heard.show(next.value),
    )
    ..listen(tableScreenProvider, (_, next) => heard.screen(next));
  await played;
  expect(sent, goesOn.length, reason: 'every event of the seat was heard');
  return (heard, replay.asked);
}

enum LobbyStart { guest, host, opening, reading, settingOut }

Future<Heard> _playLobby(
  LobbyStart start,
  List<Json> batch,
  Hearing hearing,
) async {
  // The table just before the batch: one player fewer, an older number.
  final told =
      batch.map((e) => e['data']).whereType<Json>().firstOrNull ??
      ContractSamples.map('ws/lobby/lobby_update')['data'] as Json;
  final players = (told['players'] as List).cast<Json>();
  final before = withValues(told, {
    'rev': 1,
    'players': players.length > 2
        ? players.sublist(0, players.length - 1)
        : players,
  });
  var after = before;
  String? gameId;
  for (final event in batch) {
    after = withValues(event['data'] as Json? ?? after, {
      if (event['rev'] case final int rev) 'rev': rev,
      if (event['host_id'] case final int id)
        'host': {'id': id, 'display_name': event['host_name']},
      if (event['game_id'] != null) 'status': 'in_game',
    });
    gameId = event['game_id'] as String? ?? gameId;
  }
  final code = before['code'] as String;
  final path = '/lobbies/$code/';
  final hostId = (before['host'] as Map)['id'] as int;
  final guests = [
    for (final p in before['players'] as List)
      if ((p as Map)['practice'] != true && (p['user'] as Map)['id'] != hostId)
        (p['user'] as Map)['id'] as int,
  ];
  final asHost = start == LobbyStart.host || start == LobbyStart.settingOut;
  final viewer = asHost ? hostId : guests.firstOrNull ?? hostId;

  final http = MockHttpClient();
  final ws = MockWebSocketChannel();
  final gameWs = MockWebSocketChannel();
  final client = AuthenticatedClient.forTesting(dio: http.dio);
  http
    ..answer('GET', path, before)
    ..answer(
      'GET',
      '/me/table/',
      serverMyTable(code: code, isHost: viewer == hostId),
    );
  final container = ProviderContainer(
    overrides: [
      authProvider.overrideWithValue(
        AuthState.authenticated(User(id: viewer, displayName: 'P$viewer')),
      ),
      authenticatedClientProvider.overrideWithValue(client),
      lobbyWebSocketFactoryProvider.overrideWithValue((_) => ws),
      gameWebSocketProvider.overrideWith((ref, id) => null),
      gameWebSocketStreamProvider.overrideWith((ref, id) => gameWs.stream),
      gameConnectionStateProvider.overrideWith(
        (ref, id) => const Stream.empty(),
      ),
      appResumesProvider.overrideWith((ref) => const Stream.empty()),
      healTimingProvider.overrideWithValue(replayTiming),
      clockProvider.overrideWithValue(() => sampleClockStart),
    ],
  );
  final heard = Heard();
  final lobby = lobbyProvider(code);
  var held = start == LobbyStart.opening
      ? http.hold(method: 'GET', path: path)
      : null;
  container
    ..listen(
      tableScreenProvider,
      (_, next) => heard.screen(next),
      fireImmediately: true,
    )
    ..listen(lobby, (_, next) => heard.show(next.value), fireImmediately: true);
  await _settle();
  final notifier = container.read(lobby.notifier);
  Future<void>? tapped;
  if (start == LobbyStart.reading) {
    held = http.hold(method: 'GET', path: path);
    tapped = notifier.refreshLobby();
  }
  if (start == LobbyStart.settingOut) {
    http.answer(
      'PATCH',
      path,
      withValues(after, {
        'rev': (after['rev'] as int) + 1,
        'lengths': {...after['lengths'] as Json, 'voting_seconds': 90},
      }),
      // The event's own lobby, whose answer to a PATCH is not in the samples.
      offContract: true,
    );
    held = http.hold(method: 'PATCH', path: path);
    tapped = notifier.setLength('voting_seconds', 90);
  }
  await _settle();
  expect(held?.length ?? 0, held == null ? 0 : 1, reason: start.name);

  http.answer('GET', path, after);
  if (gameId != null) {
    http
      ..answer(
        'GET',
        '/me/table/',
        serverMyTable(
          code: code,
          status: 'in_game',
          isHost: viewer == hostId,
          gameId: gameId,
        ),
      )
      ..answer(
        'GET',
        '/onuw/games/$gameId/me/',
        withValues(_views.first, {'game_id': gameId, 'player_id': viewer}),
      );
  }
  await _hear(ws, batch, hearing);
  if (held != null) {
    http
      ..stopHolding(method: 'GET', path: path)
      ..stopHolding(method: 'PATCH', path: path);
    held.releaseAll();
    await tapped;
    await _settle();
  }
  heard.asked = _counts(http);
  await _settle();
  if (http.requests.length != heard.asked.values.fold(0, _plus)) {
    heard.faults.add('the phone goes on asking');
  }
  heard
    ..atRest(path, container.read(lobby))
    ..atRest('/me/table/', container.read(myTableProvider))
    ..show(container.read(lobby).value)
    ..show(notifier.gameId);
  final notSent = container.read(lobby).value?.notSent ?? false;
  if (notSent) heard.faults.add('"Not sent."');
  if (gameId != null) {
    heard
      ..atRest('the game', container.read(liveGameProvider(gameId)))
      ..show(container.read(liveGameProvider(gameId)).value);
  }
  container.dispose();
  return heard;
}

Future<List<String>> _lobbyDifferences(List<Json> batch) async {
  final differences = <String>[];
  for (final start in LobbyStart.values) {
    final once = await _playLobby(start, batch, Hearing.once);
    for (final hearing in [Hearing.atOnce, Hearing.afterItLanded]) {
      final twice = await _playLobby(start, batch, hearing);
      differences.addAll(
        _differences('${start.name}, ${hearing.name}', once, twice),
      );
    }
  }
  return differences;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the game: heard twice shows what once shows', () {
    final events = _events('game');
    for (final MapEntry(key: name, value: event) in events.entries) {
      test(name, () async {
        expect(await _gameDifferences([event]), isEmpty);
      });
    }

    for (final names in const [
      ['me_night', 'night_window_2'],
      ['me_talk', 'phase_change_discussion', 'progress_talk_open'],
      ['me_vote', 'phase_change_voting', 'progress_vote_open'],
      ['me_results', 'vote_reveal', 'game_results'],
      ['vote_reveal', 'game_results'],
      ['player_left', 'host_changed_handover'],
    ]) {
      test('the whole batch: ${names.join(', ')}', () async {
        final batch = [for (final name in names) events['ws/game/$name']!];
        expect(await _gameDifferences(batch), isEmpty);
      });
    }

    for (final seat in ContractSamples.stream(_stream).keys) {
      test("$seat's whole recorded game, its own taps among it: no state, "
          'screen or request more', () async {
        final (once, asked) = await _playSeat(seat, Twice.never);
        expect(once.shown.length, greaterThan(10));
        for (final twice in [Twice.eachEvent, Twice.eachBatch]) {
          final (heard, askedNow) = await _playSeat(seat, twice);
          expect(_differences(twice.name, once, heard), isEmpty);
          expect(askedNow, asked, reason: twice.name);
        }
      });
    }
  });

  group('the lobby: heard twice shows what once shows', () {
    final events = _events('lobby');
    for (final MapEntry(key: name, value: event) in events.entries) {
      test(name, () async {
        expect(await _lobbyDifferences([event]), isEmpty);
      });
    }

    for (final names in const [
      ['player_joined', 'lobby_update'],
      ['player_left', 'host_changed_transferred', 'lobby_update'],
    ]) {
      test('the whole batch: ${names.join(', ')}', () async {
        final batch = [for (final name in names) events['ws/lobby/$name']!];
        expect(await _lobbyDifferences(batch), isEmpty);
      });
    }

    test('game_started twice opens the game once', () async {
      final started = events['ws/lobby/game_started']!;
      for (final start in LobbyStart.values) {
        for (final hearing in Hearing.values) {
          final heard = await _playLobby(start, [started], hearing);
          final games = [for (final s in heard.screens) s.gameId];
          final opened = [
            for (final (i, id) in games.indexed)
              if (id != null && (i == 0 || games[i - 1] != id)) id,
          ];
          expect(opened, [
            started['game_id'],
          ], reason: '${start.name}, ${hearing.name}: ${heard.screens}');
        }
      }
    });
  });
}
