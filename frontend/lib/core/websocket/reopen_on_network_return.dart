import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider;

import 'network_returns_stub.dart'
    if (dart.library.js_interop) 'network_returns_web.dart'
    as platform;
import 'reconnecting_websocket.dart';

/// An event each time the phone is on a network again, or on another one
/// (Wi-Fi to mobile data). What was open before it is most likely dead, and
/// nothing else says so. The Android app never hears one. Tests give it.
final networkReturnsProvider = Provider<Stream<void>>(
  (ref) => platform.networkReturns(),
);

/// Whether the phone itself says it is on no network now. Believed only when
/// it says so: a phone on a network may still reach nothing, and the Android
/// app never says. Tests give it.
final noNetworkProvider = Provider<bool Function()>(
  (ref) => platform.noNetwork,
);

/// [ws] is opened again the moment the network [returns]
/// ([ReconnectingWebSocket.networkReturned]), not when its silence is noticed
/// two beats later. Held for the socket's life.
void reopenOnNetworkReturn(ReconnectingWebSocket ws, Stream<void> returns) {
  final heard = returns.listen((_) => ws.networkReturned());
  ws.whenDisposed(() => unawaited(heard.cancel()));
}
