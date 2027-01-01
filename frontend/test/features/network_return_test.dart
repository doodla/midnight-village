import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/core/websocket/reopen_on_network_return.dart';
import 'package:midnight_village/core/websocket/websocket_channel.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/game/presentation/game_socket.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';
import 'package:mocktail/mocktail.dart';

// Both sockets the app makes for itself open again the moment the network
// returns, for as long as they live (`reopenOnNetworkReturn`).

class _Tokens extends Mock implements TokenStorage {}

void main() {
  late StreamController<void> returns;
  late ProviderContainer container;
  late int opened;

  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    addTearDown(binding.reset);
    opened = 0;
    final tokens = _Tokens();
    // Each opening reads the sign-in once, first; a test's network answers
    // none, so the first fails and the next waits its second.
    when(() => tokens.accessToken).thenAnswer((_) async {
      opened++;
      return null;
    });
    returns = StreamController<void>.broadcast(sync: true);
    container = ProviderContainer(
      overrides: [
        tokenStorageProvider.overrideWithValue(tokens),
        networkReturnsProvider.overrideWithValue(returns.stream),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<void> opensAgainWhileItLives(ReconnectingWebSocket ws) async {
    await ws.connectionState.firstWhere(
      (state) => state == WebSocketConnectionState.reconnecting,
    );
    await pumpEventQueue();
    expect(opened, 1);
    returns.add(null);
    expect(opened, 2);
    // And one that has only begun to open, which `verify` would leave alone:
    // microtasks alone, so that no answer from the network comes in between.
    for (var i = 0; i < 20; i++) {
      await Future<void>.value();
    }
    returns.add(null);
    expect(opened, 3);
    ws.dispose();
    expect(returns.hasListener, isFalse);
  }

  test('the game\'s', () async {
    final sub = container.listen(gameWebSocketProvider('g'), (_, _) {});
    await opensAgainWhileItLives(sub.read()!);
  });

  test('the lobby\'s', () async {
    final sub = container.listen(lobbyWebSocketFactoryProvider, (_, _) {});
    await opensAgainWhileItLives(sub.read()('ABC123') as ReconnectingWebSocket);
  });
}
