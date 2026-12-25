import 'package:flutter/foundation.dart';

import '../skin/art_set.dart' show TokenId;

/// Somebody at the table before the game, as the board shows them.
@immutable
class LobbyFriend {
  const LobbyFriend({
    required this.id,
    required this.name,
    required this.token,
    this.away = false,
    this.practice = false,
  });

  final int id;
  final String name;
  final TokenId? token;

  /// Their phone has dropped: their name and their window are dimmed.
  final bool away;

  /// Played by the server.
  final bool practice;

  @override
  bool operator ==(Object other) =>
      other is LobbyFriend &&
      other.id == id &&
      other.name == name &&
      other.token == token &&
      other.away == away &&
      other.practice == practice;

  @override
  int get hashCode => Object.hash(id, name, token, away, practice);
}

/// Which of the ten places each friend has, kept while the table fills: the
/// viewer the first, a newcomer the first free one, and nobody moves when
/// another leaves.
class LobbySeats {
  LobbySeats(this.self);

  final int self;
  final _of = <int, int>{};

  /// The place of each of [friends] now, by their id.
  Map<int, int> follow(List<LobbyFriend> friends) {
    final here = {for (final friend in friends) friend.id};
    _of.removeWhere((id, _) => !here.contains(id));
    if (here.contains(self)) _of[self] = 0;
    for (final friend in friends) {
      if (_of.containsKey(friend.id)) continue;
      final taken = _of.values.toSet();
      var free = 1;
      while (taken.contains(free)) {
        free++;
      }
      _of[friend.id] = free;
    }
    return Map.of(_of);
  }
}
