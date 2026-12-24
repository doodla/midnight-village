part of 'lobby_notifier.dart';

/// Whether this phone's player has left the table, whatever order the word of
/// it arrives in.
mixin _LobbyOffTable on _$LobbyNotifier {
  // What this part uses of the others, defined in [LobbyNotifier].
  LobbyState? get _current;
  abstract SettingsLane _lane;
  int? get _me;

  /// This player is no longer at the table: its own leave was answered, or the
  /// newest lobby told (a `lobby_update`, held for a read or not, or a read)
  /// lists it no more. The next game is then not this phone's, whatever an
  /// older lobby lists.
  bool _offTable = false;

  /// The table and `rev` [_offTable] was last told at: older word, however
  /// late it arrives, changes nothing.
  ({Object table, int rev})? _seatRev;

  /// How many `lobby_update`s without this player were heard.
  int _toldOff = 0;

  /// Notes from a lobby whether this player is at it. A [read] counts only
  /// when its `rev` is newer: one at the same `rev` may have been asked for
  /// before a leave.
  void _noteSeat(LobbyState told, {bool read = false}) {
    final me = _me;
    if (me == null) return;
    final rev = told.rev;
    final table = LobbyNotifier._tableOf(told);
    if (rev == null) {
      if (read) return;
    } else {
      if (_seatRev case (
        table: final of,
        rev: final held,
      ) when of == table && (read ? rev <= held : rev < held)) {
        return;
      }
      _seatRev = (table: table, rev: rev);
    }
    _offTable = told.players.every((p) => p.id != me);
    if (_offTable && !read) _toldOff++;
  }

  /// This phone's leave was answered. Word of it heard since the tap
  /// ([toldOff] before it) already says more: the player may be back.
  void _noteLeft({required int toldOff}) {
    if (_toldOff != toldOff) return;
    _offTable = true;
    final current = _current;
    if (current == null) return;
    final table = LobbyNotifier._tableOf(current);
    final shown = _lane.heldRev(table: table);
    if (shown == null) return;
    if (_seatRev case (
      table: final of,
      rev: final held,
    ) when of == table && held >= shown) {
      return;
    }
    _seatRev = (table: table, rev: shown);
  }

  void _forgetSeat() {
    _offTable = false;
    _seatRev = null;
  }
}
