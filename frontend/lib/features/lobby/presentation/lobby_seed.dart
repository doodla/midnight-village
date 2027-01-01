part of 'lobby_notifier.dart';

/// The lobby the server just answered a start or a join with, so the
/// table's first read uses it instead of asking again (one slot: the table
/// this phone just sat down at). [settled]: nobody else can have changed it
/// since (a table just opened: only its host knows the code); otherwise it
/// is read once more as soon as its socket is up, for anything said before
/// the socket listened.
class LobbySeed {
  ({LobbyState lobby, bool settled})? _seed;

  void put(LobbyState lobby, {required bool settled}) =>
      _seed = (lobby: lobby, settled: settled);

  /// The seed for table [code], once.
  ({LobbyState lobby, bool settled})? take(String code) {
    final seed = _seed;
    if (seed == null || seed.lobby.code != code) return null;
    _seed = null;
    return seed;
  }

  void clear() => _seed = null;
}

@Riverpod(keepAlive: true)
LobbySeed lobbySeed(Ref ref) => LobbySeed();
