import 'dart:async';

import 'package:web/web.dart' as web;

/// Null when the page was loaded in sight; else completes as it first comes
/// into sight. Flutter does not say it: it takes every page for seen from
/// the start, so nothing "resumes".
Future<void>? unseenUntil() {
  if (!web.document.hidden) return null;
  return const web.EventStreamProvider<web.Event>('visibilitychange')
      .forTarget(web.document)
      .firstWhere((_) => !web.document.hidden)
      .then((_) {});
}

/// Calls [then] each time the page comes back from the browser's memory, as
/// Safari's Back brings it. Returns what stops it.
void Function() onReturnFromMemory(void Function() then) {
  final shown = const web.EventStreamProvider<web.PageTransitionEvent>(
    'pageshow',
  ).forTarget(web.window).listen((event) => event.persisted ? then() : null);
  return () => unawaited(shown.cancel());
}
