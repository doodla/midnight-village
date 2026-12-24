import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/core/websocket/reopen_on_network_return.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/game/presentation/game_socket.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';
import 'package:mocktail/mocktail.dart';

// Both sockets the app makes for itself listen for the network's return, for
// as long as they live (`reopenOnNetworkReturn`).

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
    // Each opening reads the sign-in once, first; none gets further here.
    when(() => tokens.accessToken).thenAnswer((_) {
      opened++;
      return Completer<String?>().future;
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

  void listensWhileItLives(ReconnectingWebSocket ws) {
    expect(opened, 1);
    expect(returns.hasListener, isTrue);
    ws.dispose();
    expect(returns.hasListener, isFalse);
  }

  test('the game\'s', () {
    final sub = container.listen(gameWebSocketProvider('g'), (_, _) {});
    listensWhileItLives(sub.read()!);
  });

  test('the lobby\'s', () {
    final sub = container.listen(lobbyWebSocketFactoryProvider, (_, _) {});
    listensWhileItLives(sub.read()('ABC123') as ReconnectingWebSocket);
  });
}
