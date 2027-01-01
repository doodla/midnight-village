import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:midnight_village/core/websocket/live_websocket_channel.dart';

// The app's own channel, for hung_socket.test.cjs to drive: `hung(url, close)`
// starts one that nobody answers, closes it (or not), starts a second and says
// after how many milliseconds that one was open, or -1 after 5 s.
void main() {
  globalContext['hung'] = ((JSString url, JSBoolean close) => _hung(
    Uri.parse(url.toDart),
    close: close.toDart,
  ).toJS).toJS;
}

Future<JSNumber> _hung(Uri uri, {required bool close}) async {
  final first = LiveWebSocketChannel(uri);
  unawaited(first.ready.catchError((Object _) {}));
  first.stream.listen((_) {}, onError: (Object _) {});
  await Future<void>.delayed(const Duration(milliseconds: 300));
  if (close) unawaited(first.close());
  final watch = Stopwatch()..start();
  final second = LiveWebSocketChannel(uri);
  final opened = await second.ready
      .then((_) => watch.elapsedMilliseconds)
      .timeout(const Duration(seconds: 5), onTimeout: () => -1);
  unawaited(second.close());
  return opened.toJS;
}
