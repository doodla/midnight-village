import 'package:flutter/foundation.dart';

import 'game_me.dart';

/// The last knock the table heard: on whom, never from whom. [count] tells a
/// second knock on the same player from the first.
@immutable
class Knock {
  const Knock(this.seat, this.count);

  final int seat;
  final int count;

  /// The server lets one through in this time, whoever knocks.
  static const apart = Duration(seconds: 5);

  /// The one player the table still waits for, whom this phone may knock for:
  /// in the talk and the vote, once this phone's own part is done. Null
  /// otherwise.
  static int? askable(GameMe me) {
    if (me.phase != GamePhase.discussion && me.phase != GamePhase.voting) {
      return null;
    }
    final pending = me.progress?.pending;
    if (pending == null || pending.length != 1) return null;
    final last = pending.single;
    return last == me.playerId || me.practiceIds.contains(last) ? null : last;
  }

  @override
  bool operator ==(Object other) =>
      other is Knock && other.seat == seat && other.count == count;

  @override
  int get hashCode => Object.hash(seat, count);
}

/// How often [seat] was knocked for, as a part of the screen counts it.
extension KnocksOn on Knock? {
  int on(int seat) => this?.seat == seat ? this!.count : 0;
}
