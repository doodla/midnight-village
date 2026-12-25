import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../healing/healing.dart';
import '../websocket/reopen_on_network_return.dart';
import '../websocket/socket_health.dart';
import 'resending.dart';

/// Tells [sending] every sign that the line is up: the phone is on a network
/// again, a socket opened or brought something, the app came back. Until each
/// of the calls returned is made.
List<void Function()> tellOfTheLine(
  Ref ref,
  Resending<Object?, Object?> sending,
) => [
  ref
      .read(networkReturnsProvider)
      .listen((_) => sending.lineIsBack(sure: true))
      .cancel,
  ref
      .read(socketHealthProvider)
      .signs
      .listen(
        (sign) => switch (sign) {
          SocketSign.opened => sending.lineIsBack(sure: false),
          SocketSign.spoke => sending.heard(),
        },
      )
      .cancel,
  ref.listen(appResumesProvider, (_, next) {
    if (next.hasValue) sending.lineIsBack(sure: false);
  }).close,
];
