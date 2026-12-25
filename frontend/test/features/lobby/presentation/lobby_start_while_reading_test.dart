import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/requests/player_request.dart' show Door;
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
import 'package:midnight_village/features/lobby/domain/meant_for.dart';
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

const _seats = [(id: _ana, name: 'Ana'), (id: 2, name: 'Bo')];

LobbyState _lobby({int? rev}) => FromSample.lobby({
  ...serverLobby(
    code: _code,
    seats: _seats,
    hostId: 2,
    roles: const {'Werewolf': 2},
  ),
  'rev': ?rev,
});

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
  _Phone({
    bool tableAnswers = true,
    bool heardBeat = true,
    HealTiming timing = testHealTiming,
  }) {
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
        healTimingProvider.overrideWithValue(timing),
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

  Future<void> atTheTable({int? rev}) async {
    await open();
    reads.single.complete(_lobby(rev: rev));
    await tick();
    expect(lobby, isNotNull);
  }

  /// At 02 with a read of the lobby hanging.
  Future<void> reading() async {
    await atTheTable();
    await readsAgain();
  }

  Future<void> readsAgain() async {
    unawaited(container.read(lobbyProvider(_code).notifier).refreshLobby());
    await tick();
    expect(reads, hasLength(2));
  }

  Future<void> hears(String event) async {
    ws.addServerEvent(event);
    await tick();
  }

  /// `/me/table/` hangs, or fails, from here on.
  void tableIsNotTold({required bool hangs}) =>
      when(service.fetchMyTable).thenAnswer(
        (_) => hangs
            ? Completer<MyTable?>().future
            : Future.error(Exception('503')),
      );

  /// Its own Leave tap, answered; the screen then asks where it sits.
  Future<void> leaves() async {
    when(
      () => service.leaveLobby(any(), _code, meant: any(named: 'meant')),
    ).thenAnswer((_) async {});
    await container.read(lobbyProvider(_code).notifier).leave();
    container.invalidate(myTableProvider);
    await tick();
  }

  /// The table's word that this player is no longer at it.
  String tableWithout({int? rev}) => GameEvents.lobbyUpdate(
    roleConfig: {'Werewolf': 2},
    code: _code,
    seats: _seats.sublist(1),
    hostId: 2,
    rev: rev,
  );

  /// The table's word that this player is at it.
  String tableWith({required int rev}) => GameEvents.lobbyUpdate(
    roleConfig: {'Werewolf': 2},
    code: _code,
    seats: _seats,
    hostId: 2,
    rev: rev,
  );

  /// Every game `/me/table/` puts this phone in from here on.
  List<String> gamesSeatedIn() {
    final games = <String>[];
    container.listen(myTableProvider, (_, next) {
      if (next.value?.gameId case final id?) games.add(id);
    });
    return games;
  }

  /// Lets what was just heard run its course: a while, then a few turns of the
  /// event loop, since on a busy machine the while can be over before the
  /// providers have had theirs.
  Future<void> tick() async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    for (var turn = 0; turn < 5; turn++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  int get tablesAsked => verify(service.fetchMyTable).callCount;
}

void main() {
  setUpAll(() {
    registerFallbackValue(Door.forTest());
    registerFallbackValue(const MeantFor.unknownGame());
  });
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

  for (final reading in [true, false]) {
    for (final tableHangs in [true, false]) {
      for (final tapped in [true, false]) {
        test('${tapped ? 'left by its own tap' : 'taken off the table'}, '
            '${reading ? 'a lobby read' : 'no read'} out, /me/table/ '
            '${tableHangs ? 'hanging' : 'failing'}: the next game does not '
            'seat this phone', () async {
          final p = _Phone();
          await (reading ? p.reading() : p.atTheTable());
          p.tableIsNotTold(hangs: tableHangs);
          final games = p.gamesSeatedIn();

          if (tapped) await p.leaves();
          await p.hears(GameEvents.playerLeft());
          await p.hears(p.tableWithout());
          await p.hears(started);
          expect(games, isEmpty);

          if (reading) {
            // Asked before it left: that lobby still lists it.
            p.reads.last.complete(_lobby());
            await p.tick();
          }
          expect(games, isEmpty);
        });
      }
    }
  }

  for (final reading in [true, false]) {
    test(
      'taken off the table ${reading ? 'while a lobby read is out' : 'with no read out'}: the next game asks where this phone sits, '
      'once',
      () async {
        final p = _Phone(timing: const HealTiming());
        await (reading ? p.reading() : p.atTheTable());
        await p.hears(p.tableWithout());
        clearInteractions(p.service);
        when(p.service.fetchMyTable).thenAnswer((_) async => null);

        await p.hears(started);
        if (reading) {
          p.reads.last.complete(_lobby());
          await p.tick();
        }

        expect(p.tablesAsked, 1);
        expect(p.container.read(myTableProvider).hasValue, isTrue);
        expect(p.table, isNull);
      },
    );
  }

  test('left, and the table\'s word of it not heard yet: the next game does '
      'not seat this phone', () async {
    final p = _Phone();
    await p.reading();
    p.tableIsNotTold(hangs: true);
    final games = p.gamesSeatedIn();

    await p.leaves();
    await p.hears(started);
    p.reads.last.complete(_lobby());
    await p.tick();

    expect(games, isEmpty);
  });

  for (final reading in [true, false]) {
    test('left and back at the table '
        '${reading ? 'while a lobby read is out' : 'with no read out'}: the '
        'next game seats it', () async {
      final p = _Phone();
      await (reading ? p.reading() : p.atTheTable());
      p.tableIsNotTold(hangs: true);

      await p.leaves();
      await p.hears(p.tableWithout());
      await p.hears(
        GameEvents.lobbyUpdate(
          roleConfig: {'Werewolf': 2},
          code: _code,
          seats: _seats,
          hostId: 2,
        ),
      );
      await p.hears(started);

      expect(p.table?.gameId, _game);
      expect(p.table?.status, TableStatus.inGame);
    });
  }

  // At the table, and `/me/table/` hangs: the next game seats the player at
  // once, whatever older word of the table came late.
  for (final reading in [true, false]) {
    test('back at the table, and the update without it arrives late '
        '${reading ? 'while a lobby read is out' : 'with no read out'}: the '
        'next game seats this phone', () async {
      final p = _Phone();
      await p.atTheTable(rev: 100);
      if (reading) await p.readsAgain();
      p.tableIsNotTold(hangs: true);

      await p.hears(p.tableWith(rev: 102));
      await p.hears(p.tableWithout(rev: 101));
      await p.hears(started);

      expect(p.table?.gameId, _game);
    });
  }

  test('off the table, then a newer lobby read lists it: the next game seats '
      'this phone', () async {
    final p = _Phone();
    await p.atTheTable(rev: 100);
    p.tableIsNotTold(hangs: true);
    await p.hears(p.tableWithout(rev: 101));
    await p.readsAgain();
    p.reads.last.complete(_lobby(rev: 102));
    await p.tick();

    await p.hears(started);

    expect(p.table?.gameId, _game);
  });

  test('left, and a read from before that lands: the next game does not seat '
      'this phone', () async {
    final p = _Phone();
    await p.atTheTable(rev: 100);
    await p.readsAgain();
    p.tableIsNotTold(hangs: true);
    final games = p.gamesSeatedIn();

    await p.leaves();
    p.reads.last.complete(_lobby(rev: 100));
    await p.tick();
    await p.hears(started);

    expect(games, isEmpty);
  });

  test('its leave answered only after it was heard of and the player is back: '
      'the next game seats this phone', () async {
    final p = _Phone();
    await p.atTheTable(rev: 100);
    p.tableIsNotTold(hangs: true);
    final answer = Completer<void>();
    when(
      () => p.service.leaveLobby(any(), _code, meant: any(named: 'meant')),
    ).thenAnswer((_) => answer.future);
    final leave = p.container.read(lobbyProvider(_code).notifier).leave();

    await p.hears(p.tableWithout(rev: 101));
    await p.hears(p.tableWith(rev: 102));
    answer.complete();
    await leave;
    await p.hears(started);

    expect(p.table?.gameId, _game);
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
