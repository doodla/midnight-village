part of 'lobby_notifier.dart';

/// Where the lobby says this phone sits: the half of [LobbyNotifier] that
/// moves the phone on when the table does (the deal's answer or
/// `game_started` seats it in the game; a lobby ahead of the phone asks
/// `/me/table/`). Model: `docs/dev/models/phone/seat/`.
mixin _LobbySeat on _$LobbyNotifier, _LobbyOffTable {
  // What this half uses of the other, defined in [LobbyNotifier].
  Future<void> refreshLobby();
  WebSocketChannelInterface? get _webSocket;
  void _applyStartedGame(String id, {required bool heard});

  /// The table status `/me/table/` was last asked again for, from a lobby
  /// that said the table had moved on ([_askWhereIfMoved]): once per change.
  String? _askedWhereAt;

  /// THE rule for a lobby that is ahead of this phone: the server says the
  /// table is in a game (or past one) and this phone knows no game of it
  /// (its `game_started` was missed: the socket was down, the phone asleep,
  /// the lobby opened after the deal). Where it sits is asked at once
  /// ([askWhere]; a read already out that says the table moved on answers
  /// it), once per change of the table's status, so a table this player
  /// joined while it played (no game of theirs to name) is not read again
  /// and again.
  void _askWhereIfMoved(LobbyState lobby) {
    if (lobby.status == 'waiting' || lobby.startedGameId != null) {
      _askedWhereAt = null;
      return;
    }
    if (_askedWhereAt == lobby.status) return;
    _askedWhereAt = lobby.status;
    // After the change that said so is applied (never inside a build).
    Timer.run(() {
      if (!ref.mounted) return;
      askWhere(
        ref,
        settledBy: (table) =>
            table == null || table.status != TableStatus.waiting,
      );
    });
  }

  /// The host, and the lobby's `rev`, [_followHost] last looked at.
  (int, int?)? _hostSeen;

  /// THE rule for who is host, whichever way the lobby hears it
  /// (`host_changed`, a `lobby_update`, a read, the answer to a change) and
  /// whichever screen shows; only the start's or the join's answer, which
  /// opens 02 with its own seat, does not come through here. Another player:
  /// 03 closes at once and for good, asking nobody. This phone's own part is
  /// not what `/me/table/` told it: that is asked again, once per `rev`, so a
  /// table of ten hears one change and only the phones whose part changed ask.
  void _followHost(LobbyState lobby) {
    final me = _me;
    if (me == null) return;
    final isHost = lobby.hostId == me;
    if (!isHost) ref.read(localStepsProvider.notifier).closeDeck();
    final seen = (
      lobby.hostId,
      _lane.heldRev(table: LobbyNotifier._tableOf(lobby)),
    );
    if (_hostSeen == seen) return;
    final moved = _hostSeen?.$1 != lobby.hostId;
    _hostSeen = seen;
    askWhere(
      ref,
      justMoved: moved,
      settledBy: (table) =>
          table == null ||
          table.lobbyCode != lobby.code ||
          table.isHost == isHost,
    );
  }

  /// Coming back to the app: the lobby is read again (and `/me/table/`,
  /// which listens to the resume itself).
  void _readOnResume() => ref.listen(appResumesProvider, (_, next) {
    if (!next.hasValue) return;
    // A socket that missed its beat while the phone was away is opened again
    // at once, and its "connected" reads the lobby; else it is read now. One
    // read either way.
    final ws = _webSocket;
    if (ws is ReconnectingWebSocket && ws.verify()) return;
    unawaited(refreshLobby());
  });

  /// The beat's token is the table's `rev` (the same for every seat): a
  /// lobby this phone holds at a lower one missed a frame on a socket that
  /// stayed alive (a deal, a change of the table), so it is read once per
  /// `rev` told; that read moves the phone on if the table did
  /// ([_askWhereIfMoved]). An older server's beat carries none. "Holds" is
  /// the lane's one number ([SettingsLane.heldRev]): every lobby and event
  /// with a `rev` moves it, so a phone that heard each frame never reads.
  int? _beatAskedRev;
  void _onBeat(Map<String, dynamic> beat) {
    final rev = beat['rev'];
    final current = _current;
    final held = current == null
        ? null
        : _lane.heldRev(table: LobbyNotifier._tableOf(current));
    if (rev is! int || held == null || rev <= held || _beatAskedRev == rev) {
      return;
    }
    _beatAskedRev = rev;
    unawaited(refreshLobby());
  }

  /// A start this phone already follows (a second word of the same deal, a
  /// late `game_started` for a game it is in or past) changes nothing: an
  /// event never moves the screen back (the model's `late`).
  bool _alreadyIn(String gameId) => _tableHeld?.hasStarted(gameId) ?? false;

  /// The starts acted on while the lobby read now out was awaited (each once),
  /// with the table this phone held as each came.
  final _startsHeld = <String, MyTable?>{};

  MyTable? get _tableHeld =>
      ref.read(myTableProvider.exists) ? ref.read(myTableProvider).value : null;

  /// `game_started` while a lobby read is out: this phone moves at once (the
  /// read may hang on a dead connection); [_offTable], it only asks where it
  /// sits. It is held as well, to be marked on the lobby that read brings
  /// ([_startReplayed]).
  void _startWhileReading(String gameId) {
    if (_startsHeld.containsKey(gameId) || _alreadyIn(gameId)) return;
    if (_offTable) return _seatIn(gameId);
    _startsHeld[gameId] = _tableHeld;
    _applyStartedGame(gameId, heard: _inTouch);
  }

  /// Whether what the socket says now is happening now, not what this phone
  /// missed while it was down.
  bool get _inTouch => switch (_webSocket) {
    final ReconnectingWebSocket ws => ws.heardBeat,
    _ => true,
  };

  /// A held start on the lobby [read] brought: the table is in that game. The
  /// phone has moved already, unless where it sits is still being asked (no
  /// lobby was loaded as the start came): this lobby says it now. Never when
  /// the phone went anywhere since: a late read does not pull it back.
  LobbyState _startReplayed(LobbyState read, String gameId) {
    if (!_startsHeld.containsKey(gameId)) return read;
    if (_tableHeld == _startsHeld[gameId]) _seatIn(gameId, lobby: read);
    return read.copyWith(status: 'in_game', startedGameId: gameId);
  }

  /// Puts this phone in the game [gameId] just started: the deal's answer or
  /// `game_started` is where it sits (a new deal is always at the night), so
  /// `/me/table/` takes that seat with no request ([seatFromServer]) and the
  /// nightfall starts at once; the game's `/me/` fills it in. Told late
  /// ([DealHeard]) the seat names no stage ([MyTable.gamePhase]). With no
  /// lobby loaded yet, a `/me/table/` already out answers instead, or the
  /// lobby once it is ([_startReplayed]). [_offTable], it is asked for. The
  /// game's socket opening checks a seat from an event behind it, and a `/me/`
  /// refused (not a player) does too (`LiveGameNotifier`).
  void _seatIn(String gameId, {LobbyState? lobby}) {
    lobby ??= _current;
    final heard = ref.read(dealHeardProvider).of(gameId);
    final viewer = _me;
    final seat = lobby == null || viewer == null || _offTable
        ? null
        : MyTable.seatedAt(
            lobby,
            viewerId: viewer,
            game: (id: gameId, phase: heard ? GamePhase.night : null),
          );
    if (viewer != null && seat != null) {
      seatFromServer(ref, viewer, seat);
    } else {
      final off = _offTable;
      askWhere(
        ref,
        settledBy: (table) => table == null ? off : table.gameId == gameId,
      );
    }
  }
}
