import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'authenticated_client.dart';

/// Each time the app comes back from hidden, the reads [client] has waited too
/// long for are asked again ([AuthenticatedClient.askAgain]). On `onShow`,
/// which comes before `onResume`: what the screens read as they resume is not
/// out yet, so nothing is asked twice. Held for [ref]'s life.
AuthenticatedClient askAgainOnReturn(Ref ref, AuthenticatedClient client) {
  final listener = AppLifecycleListener(onShow: client.askAgain);
  ref.onDispose(listener.dispose);
  return client;
}
