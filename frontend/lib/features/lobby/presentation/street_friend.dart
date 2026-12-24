import 'package:flutter/foundation.dart' show immutable;

import '../../../design_system/skin/art_set.dart' show TokenId;

/// A friend at the table, as the street shows them.
@immutable
class StreetFriend {
  const StreetFriend({
    required this.id,
    required this.name,
    required this.token,
    this.own = false,
    this.practice = false,
    this.away = false,
    this.taps = false,
  });

  final int id;
  final String name;
  final TokenId? token;
  final bool own;
  final bool practice;

  /// Their phone dropped: the light burns low, sign and name stay.
  final bool away;

  /// A tap on their house or name does something ([FriendStreet.onTap]).
  final bool taps;

  /// Whether [other] looks the same on the street, their light aside.
  bool looksLike(StreetFriend other) =>
      id == other.id &&
      name == other.name &&
      token == other.token &&
      own == other.own &&
      practice == other.practice;
}
