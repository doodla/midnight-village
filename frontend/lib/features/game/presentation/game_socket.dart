import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/websocket/open_socket.dart';
import '../../../core/websocket/reconnecting_websocket.dart';
import '../../../core/websocket/websocket_channel.dart';
import '../../auth/presentation/auth_notifier.dart';

/// Where this phone is in a game, as its socket's address says it
/// ([ReconnectingWebSocket.at]): the stage held in the beat's words
/// (`night.2`), or `none` until a game is loaded and at the results until
/// they are held: the server then sends them on the line. The live game says
/// it; kept apart from the socket, which the live game itself listens to.
class GamePlace {
  static const none = 'none';

  String Function() says = () => none;

  // Held by both the socket and the game. A game rebuilt while the socket
  // stays up cannot take a late reply for a new tap.
  int _lastId = 0;
  int nextTapId() => ++_lastId;
}

final gamePlaceProvider = Provider.autoDispose.family<GamePlace, String>(
  (ref, gameId) => GamePlace(),
);

/// The game's socket (`/ws/game/<id>/`), open while a game listens to it
/// (autoDispose: a game no longer shown closes its socket).
///
/// In tests, override [gameWebSocketStreamProvider] and
/// [gameConnectionStateProvider] instead: those are what the game reads.
final gameWebSocketProvider = Provider.autoDispose
    .family<ReconnectingWebSocket?, String>((ref, gameId) {
      final place = ref.watch(gamePlaceProvider(gameId));
      final ws = ref.watch(socketOpenerProvider)(
        ref.watch(tokenStorageProvider),
        SocketPath.game(gameId),
        at: () => place.says(),
      );
      ref.onDispose(ws.dispose);
      return ws;
    }, name: 'gameWebSocketProvider');

/// The game's socket events (null: no socket, as in a unit test that calls
/// the handlers itself).
final gameWebSocketStreamProvider = Provider.autoDispose
    .family<Stream<dynamic>?, String>((ref, gameId) {
      return ref.watch(gameWebSocketProvider(gameId))?.stream;
    }, name: 'gameWebSocketStreamProvider');

/// The game socket's connection state: the shell's offline lantern and the
/// game's fetch on reconnect read it.
final gameConnectionStateProvider = StreamProvider.autoDispose
    .family<WebSocketConnectionState, String>((ref, gameId) {
      final ws = ref.watch(gameWebSocketProvider(gameId));
      if (ws == null) {
        return Stream.value(WebSocketConnectionState.connected);
      }
      return ws.connectionState;
    }, name: 'gameConnectionStateProvider');
