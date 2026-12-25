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
