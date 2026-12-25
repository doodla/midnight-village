import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_notifier.dart';
import '../domain/lobby_state.dart';

/// This player's own name follows the tables: the one owner of it on this
/// phone. The account takes it from every lobby the phone shows, whichever way
/// that came, so the two never differ for longer than the table is unread.
class OwnName {
  OwnName(this._ref);

  final Ref _ref;

  /// The newest lobby the name was taken from.
  LobbyState? _newest;

  /// The phone shows [lobby] (`LobbyNotifier._admit`).
  void shown(LobbyState lobby) {
    _newest = lobby;
    // Not in this task: a lobby's first read is shown while its provider is
    // being built, when no other may change.
    scheduleMicrotask(_take);
  }

  /// [lobby] answers a new name the player asked for at a table they have left
  /// since. A name is changed only from a table one sits at, so what another
  /// table has said since is newer.
  void late(LobbyState lobby) {
    final newest = _newest;
    if (newest != null &&
        (newest.tableId != lobby.tableId ||
            (newest.rev ?? 0) > (lobby.rev ?? 0))) {
      return;
    }
    shown(lobby);
  }

  void _take() {
    if (!_ref.mounted) return;
    if (_ref.read(authProvider) case AuthAuthenticated(:final user)) {
      final told = _newest?.nameOf(user.id);
      if (told == null || told == user.displayName) return;
      unawaited(_ref.read(authProvider.notifier).renamed(user.id, told));
    }
  }
}

final ownNameProvider = Provider<OwnName>(OwnName.new);
