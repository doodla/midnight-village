import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../websocket/reopen_on_network_return.dart';
import 'authenticated_client.dart';

/// Each time the app comes back, the reads [client] has waited too long for
/// are asked again ([AuthenticatedClient.askAgain]). Held for [ref]'s life.
AuthenticatedClient askAgainOnReturn(Ref ref, AuthenticatedClient client) {
  ref.onDispose(client.close);
  onReturn(ref, client.askAgain);
  return client;
}

/// [back] runs each time the app comes back. On `onResume`, not `onShow`: a
/// browser that sends `blur` after hiding the page makes `onShow` fire as the
/// player leaves. The same each time the network returns to an app that never
/// left ([networkReturnsProvider]). Held for [ref]'s life.
void onReturn(Ref ref, void Function() back) {
  final listener = AppLifecycleListener(onResume: back);
  ref.onDispose(listener.dispose);
  final heard = ref.watch(networkReturnsProvider).listen((_) => back());
  ref.onDispose(heard.cancel);
}
