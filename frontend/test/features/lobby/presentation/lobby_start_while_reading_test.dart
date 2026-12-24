import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/storage/device_preferences.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/core/websocket/websocket_channel.dart';
import 'package:midnight_village/design_system/skin/skin_choice.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/game/domain/game_me.dart'
    show GamePhase;
import 'package:midnight_village/features/lobby/data/lobby_service.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';
import 'package:midnight_village/features/lobby/domain/where_am_i.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';
import 'package:midnight_village/features/lobby/presentation/where_am_i_provider.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/contract/from_sample.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/live_game_setup.dart' show testHealTiming;
import '../../../helpers/mock_websocket.dart';

// `game_started` while a lobby read is out: acted on at once (the read may
// hang on a dead connection), the other events held for that read as before,
// and the read, however late, never takes the phone out of the game.

class _Service extends Mock implements LobbyService {}

const _ana = 1;
const _code = 'K7QX4M';
const _game = 'game-two';

LobbyState _lobby() => FromSample.lobby(
  serverLobby(
    code: _code,
    seats: [(id: _ana, name: 'Ana'), (id: 2, name: 'Bo')],
    hostId: 2,
    roles: const {'Werewolf': 2},
  ),
);

/// A connection that has carried no beat yet.
class _JustOpened extends Fake implements ReconnectingWebSocket {
  _JustOpened(this._ws);

  final MockWebSocketChannel _ws;

  @override
  bool get heardBeat => false;

  @override
  Stream<dynamic> get stream => _ws.stream;

  @override
  Stream<WebSocketConnectionState> get connectionState => const Stream.empty();

  @override
  Future<void> close([int? code, String? reason]) => _ws.close(code, reason);
}

class _Phone {
  /// [heardBeat] false: the lobby's socket has just opened, so what it says is
  /// what this phone missed (`DealHeard`).
  _Phone({bool tableAnswers = true, bool heardBeat = true}) {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    when(() => service.fetchLobby(_code)).thenAnswer((_) {
      final read = Completer<LobbyState>();
      reads.add(read);
      return read.future;
    });
    when(service.fetchMyTable).thenAnswer(
      (_) async => tableAnswers
          ? FromSample.myTable(serverMyTable(code: _code))
          : await Completer<MyTable?>().future,
    );
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWithValue(
          AuthState.authenticated(User(id: _ana, displayName: 'Ana')),
        ),
        lobbyServiceProvider.overrideWithValue(service),
        lobbyWebSocketFactoryProvider.overrideWithValue(
          (_) => heardBeat ? ws : _JustOpened(ws),
        ),
        devicePreferencesProvider.overrideWithValue(DevicePreferences()),
        healTimingProvider.overrideWithValue(testHealTiming),
      ],
    );
    addTearDown(container.dispose);
  }

  final service = _Service();
  final ws = MockWebSocketChannel();
  final reads = <Completer<LobbyState>>[];
  late final ProviderContainer container;

  LobbyState? get lobby => container.read(lobbyProvider(_code)).value;
  MyTable? get table => container.read(myTableProvider).value;

  Future<void> open() async {
    container
      ..listen(myTableProvider, (_, _) {})
      ..listen(lobbyProvider(_code), (_, _) {});
    await tick();
    expect(reads, hasLength(1));
  }

  Future<void> atTheTable() async {
    await open();
    reads.single.complete(_lobby());
    await tick();
    expect(lobby, isNotNull);
  }

  /// At 02 with a read of the lobby hanging.
  Future<void> reading() async {
    await atTheTable();
    unawaited(container.read(lobbyProvider(_code).notifier).refreshLobby());
    await tick();
    expect(reads, hasLength(2));
  }

  Future<void> hears(String event) async {
    ws.addServerEvent(event);
    await tick();
  }

  Future<void> tick() => Future<void>.delayed(const Duration(milliseconds: 10));

  int get tablesAsked => verify(service.fetchMyTable).callCount;
}

void main() {
  final started = GameEvents.gameStarted(gameId: _game);

  test('a lobby read hangs: the phone is in the game on the event, with no '
      'request', () async {
    final p = _Phone();
    await p.reading();
    clearInteractions(p.service);

    await p.hears(started);

    expect(p.table?.gameId, _game);
    expect(p.table?.status, TableStatus.inGame);
    expect(p.lobby?.startedGameId, _game);
    verifyNever(p.service.fetchMyTable);
    verifyNever(() => p.service.fetchLobby(_code));
  });

  test('that read landing late, from before the deal, does not take the '
      'phone back', () async {
    final p = _Phone();
    await p.reading();
    await p.hears(started);
    clearInteractions(p.service);

    p.reads.last.complete(_lobby());
    await p.tick();

    expect(p.table?.gameId, _game);
    expect(p.table?.status, TableStatus.inGame);
    expect(p.lobby?.status, 'in_game');
    expect(p.lobby?.startedGameId, _game);
    verifyNever(p.service.fetchMyTable);
  });

  test('the first read landing after the phone left the table for the game '
      'is let go, with no error', () async {
    final errors = <Object?>[];
    void note(LogEvent event) {
      if (event.level.value >= Level.error.value) errors.add(event.error);
    }

    Logger.addLogListener(note);
    addTearDown(() => Logger.removeLogListener(note));
    final p = _Phone();
    await p.open();
    await p.hears(started);
    p.container.dispose();

    p.reads.single.complete(_lobby());
    await p.tick();

    expect(errors, isEmpty);
  });

  test('that read failing late leaves the phone in the game', () async {
    final p = _Phone();
    await p.reading();
    await p.hears(started);

    p.reads.last.completeError(Exception('timed out'));
    await p.tick();

    expect(p.table?.gameId, _game);
    expect(p.lobby?.status, 'in_game');
    expect(p.lobby?.startedGameId, _game);
  });

  test('the table went back to waiting before that read landed: the start '
      'held with it does not pull the phone into the game again', () async {
    final p = _Phone();
    await p.reading();
    await p.hears(started);
    final back = p.table!.backToWaiting();
    seatFromServer(p.container.read(_refProvider), _ana, back);
    await p.tick();

    p.reads.last.complete(_lobby());
    await p.tick();

    expect(p.table?.status, TableStatus.waiting);
  });

  test('told twice of the same game, loaded or while a read hangs: moved '
      'once, nothing asked', () async {
    final p = _Phone();
    await p.reading();
    clearInteractions(p.service);
    final tables = <MyTable?>[];
    p.container.listen(myTableProvider, (_, next) {
      if (!next.isLoading) tables.add(next.value);
    });

    await p.hears(started);
    await p.hears(started);
    p.reads.last.complete(_lobby());
    await p.tick();
    await p.hears(started);

    expect(tables.map((t) => t?.gameId), [_game]);
    expect(p.lobby?.startedGameId, _game);
    verifyNever(p.service.fetchMyTable);
    verifyNever(() => p.service.fetchLobby(_code));
  });

  test('told twice before any lobby is loaded: the read of where it sits is '
      'not asked again, and the lobby read, landing first, seats it', () async {
    final p = _Phone(tableAnswers: false);
    await p.open();
    expect(p.tablesAsked, 1);

    await p.hears(started);
    await p.hears(started);
    verifyNever(p.service.fetchMyTable);

    p.reads.single.complete(_lobby());
    await p.tick();

    expect(p.table?.gameId, _game);
    expect(p.lobby?.startedGameId, _game);
    verifyNever(p.service.fetchMyTable);
  });

  for (final heardBeat in [true, false]) {
    for (final tableAnswers in [true, false]) {
      test('the first lobby read, from before the deal, lands after the word '
          '(${heardBeat ? 'live' : 'told late'}, where it sits '
          '${tableAnswers ? 'known' : 'not known'}): in the game', () async {
        final p = _Phone(tableAnswers: tableAnswers, heardBeat: heardBeat);
        await p.open();
        expect(p.table?.status, tableAnswers ? TableStatus.waiting : null);
        when(
          p.service.fetchMyTable,
        ).thenAnswer((_) => Completer<MyTable?>().future);

        await p.hears(started);
        p.reads.single.complete(_lobby());
        await p.tick();

        expect(p.table?.gameId, _game);
        expect(p.table?.status, TableStatus.inGame);
        expect(p.table?.gamePhase, heardBeat ? GamePhase.night : null);
        expect(p.lobby?.startedGameId, _game);
      });
    }
  }

  test('a seat that names the game but still waits is put right by the next '
      'word of it; one back from it, at its results, is not', () async {
    final p = _Phone();
    await p.atTheTable();
    final ref = p.container.read(_refProvider);
    MyTable waiting(String phase) => FromSample.myTable(
      serverMyTable(code: _code, gameId: _game, phase: phase),
    )!;
    seatFromServer(ref, _ana, waiting('results'));
    await p.tick();
    await p.hears(started);
    expect(p.table?.status, TableStatus.waiting);

    seatFromServer(ref, _ana, waiting('night'));
    await p.tick();
    await p.hears(started);
    expect(p.table?.status, TableStatus.inGame);
  });

  test('the other events wait for the read, in their order', () async {
    final p = _Phone();
    await p.reading();

    await p.hears(GameEvents.lobbyUpdate(roleConfig: {'Robber': 1}));
    await p.hears(started);
    await p.hears(GameEvents.lobbyUpdate(roleConfig: {'Seer': 1}));
    expect(p.lobby?.roleConfig, {'Werewolf': 2});

    p.reads.last.complete(_lobby());
    await p.tick();

    expect(p.lobby?.roleConfig, {'Seer': 1});
    expect(p.lobby?.startedGameId, _game);
    expect(p.table?.gameId, _game);
  });
}

final _refProvider = Provider<Ref>((ref) => ref);
