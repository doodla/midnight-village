import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

Stream<void> networkReturns() => Stream.multi((out) {
  final heard = [
    const web.EventStreamProvider<web.Event>(
      'online',
    ).forTarget(web.window).listen(out.add),
  ];
  final link = _link;
  if (link != null) {
    var was = _kind(link);
    heard.add(
      const web.EventStreamProvider<web.Event>('change').forTarget(link).listen(
        (_) {
          // It also fires as the browser's guess of the speed moves: only
          // another kind counts, and one after none is what `online` says.
          final before = was;
          final now = was = _kind(link);
          if (before != null && now != null && before != now) out.add(null);
        },
      ),
    );
  }
  out.onCancel = () => Future.wait([for (final it in heard) it.cancel()]);
});

bool noNetwork() => !web.window.navigator.onLine;

/// The browser's word on the network it is on (Chrome on Android; Safari and
/// Firefox have none).
web.EventTarget? get _link => (web.window.navigator as JSObject)
    .getProperty<web.EventTarget?>('connection'.toJS);

/// `wifi`, `cellular`, ...; null when there is no network or it is not said.
String? _kind(web.EventTarget link) {
  final kind = (link as JSObject).getProperty<JSString?>('type'.toJS)?.toDart;
  return kind == 'none' ? null : kind;
}
