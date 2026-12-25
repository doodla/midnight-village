import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/websocket/open_socket.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/game/presentation/game_socket.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/game_events.dart';
import '../helpers/live_game_setup.dart';
import '../helpers/mock_websocket.dart';

// A socket's address says where the phone is as it opens (`at=`), anew at each
// opening, so the server can send what the phone missed (contract, section 8).

class _Tokens extends Mock implements TokenStorage {}

void main() {
  late List<Uri> opened;
  late List<MockWebSocketChannel> channels;

  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    addTearDown(binding.reset);
    ReconnectingWebSocket.forgetTheBeat();
    opened = [];
    channels = [];
  });

  MockWebSocketChannel channel(Uri address) {
    opened.add(address);
    return (channels..add(MockWebSocketChannel())).last;
  }

  List<String?> said() => [for (final o in opened) o.queryParameters['at']];

  /// The network returns: the socket is opened again at once.
  Future<void> reopen(LiveGameSetup setup) async {
    setup.container
        .read(gameWebSocketProvider(setup.gameId))!
        .networkReturned();
    await setup.settle();
  }

  test('a game: none until one is loaded, then the stage held, in the '
      "beat's words, whichever way it came", () async {
    final setup = LiveGameSetup.create(
      recordedMe('me_choose_prompt_seer'),
      channels: channel,
    );
    addTearDown(setup.dispose);
    final reads = setup.http.hold(
      method: 'GET',
      path: '/onuw/games/${setup.gameId}/me/',
    );
    final loaded = setup.load();
    await setup.settle();
    await reopen(setup);
    expect(said(), ['none', 'none']);

    setup.http.stopHolding(
      method: 'GET',
      path: '/onuw/games/${setup.gameId}/me/',
    );
    reads.releaseAll();
    await loaded;
    await setup.settle();
    await reopen(setup);
    channels.last.addServerEvent(
      GameEvents.ownView(recordedMe('me_discussion_choose_seer')),
    );
    await reopen(setup);
    channels.last.addServerEvent(
      GameEvents.ownView(recordedMe('me_voting_unpicked')),
    );
    await reopen(setup);
    expect(said().skip(2), ['night.2', 'discussion.0', 'voting.0']);
  });

  test('the address of a line opened by itself: that, and the stage, which is '
      'the whole table\'s, the same for a seer and a sleeper', () async {
    for (final me in ['me_choose_prompt_seer', 'me_choose_prompt_villager']) {
      final setup = LiveGameSetup.create(recordedMe(me), channels: channel);
      addTearDown(setup.dispose);
      await setup.load();
      await setup.settle();
      await reopen(setup);
      expect(opened.last.queryParameters, {'at': 'night.2', 'auto': '1'});
      expect(opened.last.path, '/ws/game/${setup.gameId}/');
    }
  });

  test('the lobby waits for the deal, at every opening', () async {
    final tokens = _Tokens();
    when(() => tokens.accessToken).thenAnswer((_) async => 'jwt');
    final container = ProviderContainer(
      overrides: [
        tokenStorageProvider.overrideWithValue(tokens),
        webSocketChannelsProvider.overrideWithValue(channel),
      ],
    );
    addTearDown(container.dispose);
    final open = container.listen(lobbyWebSocketFactoryProvider, (_, _) {});
    final ws = open.read()('ABC123') as ReconnectingWebSocket;
    addTearDown(ws.dispose);
    await pumpEventQueue();
    ws.networkReturned();
    await pumpEventQueue();
    expect(said(), ['waiting', 'waiting']);
    expect(opened.first.queryParameters, {'token': 'jwt', 'at': 'waiting'});
    expect(opened.last.queryParameters, {
      'token': 'jwt',
      'at': 'waiting',
      'auto': '1',
    });
    expect(opened.last.path, '/ws/lobby/ABC123/');
  });
}
