import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'authenticated_client.dart';

/// Each time the app comes back, the reads [client] has waited too long for
/// are asked again ([AuthenticatedClient.askAgain]). On `onResume`, not
/// `onShow`: a browser that sends `blur` after hiding the page makes `onShow`
/// fire as the player leaves. Held for [ref]'s life.
AuthenticatedClient askAgainOnReturn(Ref ref, AuthenticatedClient client) {
  final listener = AppLifecycleListener(onResume: client.askAgain);
  ref.onDispose(listener.dispose);
  return client;
}
