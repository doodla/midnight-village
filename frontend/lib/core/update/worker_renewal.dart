/// The page's service worker as far as renewing is concerned (the browser's
/// `ServiceWorkerRegistration`; a test brings a fake).
abstract interface class WorkerRegistration {
  /// Asks the browser to look for a new worker (`registration.update()`).
  Future<void> update();

  /// Completes when the worker that is being installed or is waiting has
  /// taken over (Flutter's generated worker skips waiting and claims its
  /// clients, so it does as soon as it is installed); completes at once when
  /// no new worker is on its way (this one is the newest); fails when the
  /// browser discards the new worker (its install failed).
  Future<void> untilCurrent();
}

/// Brings the page's service worker up to date, before the page reloads for
/// a new build, WITHOUT letting go of anything: the worker and its caches
/// stay as they are until the new worker has taken over, so a connection
/// that drops now leaves the old build running, never the browser's
/// offline page. True: the reload may go (the new worker serves it, or there
/// is no worker). False: the update failed or the browser discarded the new
/// worker; nothing was changed, and the app tries again at its next look.
/// It waits for the browser to say which, however long a slow phone or a
/// slow line takes to install the new worker: no time is assumed.
Future<bool> renewWorker({
  required Future<WorkerRegistration?> Function() registration,
}) async {
  try {
    final current = await registration();
    if (current == null) return true;
    await current.update();
    await current.untilCurrent();
    return true;
  } catch (_) {
    return false;
  }
}
