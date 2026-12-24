import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/storage/device_preferences.dart';
import 'package:midnight_village/design_system/skin/skin_choice.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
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

class _Phone {
  _Phone({bool tableAnswers = true}) {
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
        lobbyWebSocketFactoryProvider.overrideWithValue((_) => ws),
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

  /// At 02, its lobby loaded.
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

  test('told twice before any lobby is loaded: where it sits is asked once, '
      'and the lobby read, landing first, seats it', () async {
    final p = _Phone(tableAnswers: false);
    await p.open();
    expect(p.tablesAsked, 1);

    await p.hears(started);
    await p.hears(started);
    final asked = p.tablesAsked;
    expect(asked, 1);

    p.reads.single.complete(_lobby());
    await p.tick();

    expect(p.table?.gameId, _game);
    expect(p.lobby?.startedGameId, _game);
    verifyNever(p.service.fetchMyTable);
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

/// The `Ref` an event's handler has.
final _refProvider = Provider<Ref>((ref) => ref);
