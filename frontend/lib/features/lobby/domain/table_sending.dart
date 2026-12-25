import 'package:flutter/foundation.dart';

import '../../../core/requests/player_request.dart';

/// The table's own taps: each leads this phone to another screen.
enum TableTap { start, playAgain, leave }

/// The table tap being sent: [lost], the player is told so and it still goes.
@immutable
class TableSending {
  const TableSending(this.tap, this.code, {this.lost = false});

  final TableTap tap;
  final String code;
  final bool lost;

  @override
  bool operator ==(Object other) =>
      other is TableSending &&
      other.tap == tap &&
      other.code == code &&
      other.lost == lost;

  @override
  int get hashCode => Object.hash(tap, code, lost);
}

/// The table is no longer the one this was tapped on: it is not sent again by
/// itself, and the player is told it was not sent.
class TableChanged extends NoLongerWanted {
  const TableChanged();
}

/// A Leave that knew of no game, refused when it was too old to be taken for
/// the one just finished: the player is told it was not sent, no copy of it
/// goes any more, and their next tap to stay takes the line down.
class LeaveTooOld implements Exception {
  const LeaveTooOld();
}
