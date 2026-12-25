import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider;

import '../config/env.dart';
import '../healing/healing.dart' show clockProvider;
import '../sleep/table_sleep_provider.dart';
import '../storage/token_storage.dart';
import 'pause_while_hidden.dart';
import 'reconnecting_websocket.dart';
import 'reopen_on_network_return.dart';

/// The server's sockets, by path.
abstract final class SocketPath {
  static String game(String gameId) => '/ws/game/$gameId/';

  static String lobby(String code) => '/ws/lobby/$code/';
}

/// Opens one socket at a server path ([SocketPath]); [at] says where this phone is, asked
/// anew at each opening ([ReconnectingWebSocket.at]).
typedef SocketOpener =
    ReconnectingWebSocket Function(
      TokenStorage tokenStorage,
      String path, {
      required String Function() at,
    });

/// THE way the app opens a socket (the lobby's, the game's): kept open
/// ([ReconnectingWebSocket]), quiet while the app is hidden, opened again as
/// the network returns, closed while the table sleeps.
final socketOpenerProvider = Provider<SocketOpener>((ref) {
  final returns = ref.watch(networkReturnsProvider);
  final channels = ref.watch(webSocketChannelsProvider);
  final sleep = ref.watch(tableSleepProvider);
  return (tokenStorage, path, {required at}) {
    final ws = ReconnectingWebSocket(
      url: '${Env.wsBaseUrl}$path',
      tokenStorage: tokenStorage,
      channelFactory: channels,
      at: at,
      expectsBeat: true,
      now: ref.read(clockProvider),
      sleep: sleep,
    );
    pauseWhileHidden(ws);
    reopenOnNetworkReturn(ws, returns);
    unawaited(ws.connect());
    return ws;
  };
});

/// What the sockets' connections are made of; null: the real ones. Tests
/// give theirs, and see each address.
final webSocketChannelsProvider = Provider<WebSocketChannelFactory?>(
  (ref) => null,
);
