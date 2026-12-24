import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../websocket/reopen_on_network_return.dart';
import 'healing.dart';

/// [read], for a provider that is retried until it answers ([retryForever]),
/// with waits that grow to 10 s while there is no network. The app coming
/// back or the network's return ([networkReturnsProvider]) ends the wait, and
/// the waits start over from the shortest: the line may not work yet. A read
/// that is out is left to answer; if it fails, the next goes at once.
Future<T> readOnReturn<T>(Ref ref, Future<T> Function() read) async {
  var failed = false;
  var returned = false;
  // Riverpod counts the tries from zero again only for a provider whose
  // dependency changed, never for one that is invalidated.
  final tries = Provider.autoDispose((_) => Object());
  ref.watch(tries);
  void again() {
    returned = true;
    if (failed && ref.mounted) ref.invalidate(tries);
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
    if (returned) again();
    rethrow;
  }
}
