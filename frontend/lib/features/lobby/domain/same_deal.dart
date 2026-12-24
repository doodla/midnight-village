import 'package:flutter/foundation.dart' show listEquals;

import 'lobby_state.dart';

/// Whether a deal at [now] is the one the host tapped for at [then]: the same
/// table, host, players and settings. Whose phone is awake is not part of it.
bool sameDeal(LobbyState then, LobbyState now) =>
    then.code == now.code &&
    then.createdAt == now.createdAt &&
    then.hostId == now.hostId &&
    listEquals(_seated(then), _seated(now)) &&
    _same(then.table.raw, now.table.raw);

List<int> _seated(LobbyState lobby) =>
    [for (final player in lobby.players) player.id]..sort();

/// Equality of two decoded JSON values, whatever the order of their keys.
bool _same(Object? a, Object? b) => switch ((a, b)) {
  (final Map<Object?, Object?> a, final Map<Object?, Object?> b) =>
    a.length == b.length &&
        a.keys.every((key) => b.containsKey(key) && _same(a[key], b[key])),
  (final List<Object?> a, final List<Object?> b) =>
    a.length == b.length &&
        [for (var i = 0; i < a.length; i++) _same(a[i], b[i])].every((s) => s),
  _ => a == b,
};
