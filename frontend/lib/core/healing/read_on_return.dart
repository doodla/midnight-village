import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../websocket/reopen_on_network_return.dart';
import 'healing.dart';

/// [read], for a provider that is retried until it answers ([retryForever]):
/// once it has failed, the app coming back or the network's return
/// ([networkReturnsProvider]) ends the wait for the next try, which grows to
/// 10 s while there is no network. A read that is out is left to answer.
Future<T> readOnReturn<T>(Ref ref, Future<T> Function() read) async {
  var failed = false;
  void again() {
    if (failed && ref.mounted) ref.invalidateSelf();
  }

  ref.listen(appResumesProvider, (_, next) {
    if (next.hasValue) again();
  });
  final returns = ref.watch(networkReturnsProvider).listen((_) => again());
  ref.onDispose(() => unawaited(returns.cancel()));
  try {
    return await read();
  } catch (_) {
    failed = true;
    rethrow;
  }
}
