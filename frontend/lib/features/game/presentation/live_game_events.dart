part of 'live_game.dart';

/// What comes in on the game's socket: this phone's own view, the table's
/// events, the socket's own state, and the seat (`/me/table/`) kept with them:
/// the half of [LiveGameNotifier] that hears (live_game.dart reads,
/// live_game_taps.dart and live_game_sending.dart send).
mixin _LiveGameEvents on _$LiveGameNotifier, _LiveGameSending, _LiveGameTaps {
  // What this half uses of the reading half, defined in [LiveGameNotifier]
  // (the sending half's it reaches as its own).
  Future<void>? get _loop;
  abstract bool _wasDisconnected;
  abstract String? _tableAskedAt;
  abstract String? _meAskedAt;
  abstract Timer? _outcomeTimer;
  void _set(LiveGame next);
  void _afterApply(GameMe me, {bool told});
  void _loadedByView();
  void _loadOutcomeSoon();
  void _reloadOutcome();
  void _invalidateTable();
  void _clearFetchFailure();
  bool _clockFromView(GameMe me);
  void _readForClock();
  void _tellClocks();

  /// A ready or a vote of this phone's is queued or out, so a count the
  /// table hears may or may not hold it yet.
  bool get _countOnItsWay {
    final box = _game.outbox;
    return [OutboxLane.ready, OutboxLane.vote].any(
      (lane) =>
          box.queued(lane) != null || box.current(lane)?.leg == Leg.inFlight,
    );
  }

  /// How many views were taken: a read that was out as one came is answered
  /// by it, should it fail.
  int _viewsTold = 0;

  /// This phone's own view ([OwnViewEvent]: as a stage opens, or as the socket
  /// opens on a phone that is behind): the server's `/me/` itself, so it is
  /// applied as a read would be, when it is of a later stage than the one held
  /// (else the held one is as new or newer: a read in the same stage was made
  /// after the stage opened). A read of the same stage already out as the view
  /// came may be older: it gives way when another follows it
  /// ([LiveGameNotifier._accept]). With nothing held it is the first load. It
  /// answers whatever a failed read was being tried again for but the clock's
  /// ([_readForClock]). False: not this phone's (another game, another
  /// player), and nothing is taken.
  ///
  /// No results are asked for: as the game ends the table's `game_results`,
  /// just after it, brings them, and as a socket opens too; should they not
  /// come, the beat just after reads them ([_beatSays]).
  bool _acceptView(GameMe me) {
    if (me.gameId != gameId || me.playerId != _viewer) return false;
    final current = state.value;
    if (_clockFromView(me)) _tellClocks();
    if (current != null && me.place <= current.server.place) return true;
    _heldProgress = null;
    _viewTaken(me, current, told: true);
    _viewsTold++;
    _clearFetchFailure();
    _set(
      current == null
          ? LiveGame._(server: me, outbox: Outbox.empty)
          : current.copyWith(
              server: me,
              outbox: _afterRead(current.outbox.afterFetch(me, 0), me),
              tableClosed: false,
              fetchFailing: false,
            ),
    );
    _loadedByView();
    _afterApply(me, told: true);
    if (_loop == null) _readForClock();
    for (final lane in OutboxLane.values) {
      _next(lane);
    }
    return true;
  }

  /// The beat's token says where the table is ([BeatEvent]). A frame lost on
  /// a socket that stays alive leaves this phone behind with nothing to heal
  /// it (no deadline at an untimed stage or at the end): the beat then reads
  /// once what it misses. Behind its stage: `/me/` (once per stage told); at
  /// the end without the results: the results; at the end of a table that
  /// moved on (play again, a new deal): where it sits now. The token is only
  /// ever behind the table's events, never ahead of them, so a phone that
  /// heard them reads nothing. A read of `/me/` that is out may have been
  /// answered before that stage: the beat waits for it ([_beatAhead]) and is
  /// weighed when it lands ([_behindBeat]).
  int? _beatAskedAt;

  /// The latest stage a beat told while a read of `/me/` was out.
  int? _beatAhead;
  bool _beatMovedAsked = false;

  /// The app's resume reopened the socket ([ReconnectingWebSocket.verify]).
  bool _reopenedOnResume = false;
  void _beatSays(BeatEvent beat) {
    final at = beat.place;
    if (at == null) return; // an older server
    final current = state.requireValue;
    final server = current.server;
    if (at > server.place) {
      if (_beatAskedAt == at) return;
      if (_loop != null) {
        _beatAhead = math.max(at, _beatAhead ?? at);
        return;
      }
      _beatAskedAt = at;
      unawaited(refresh());
      return;
    }
    if (beat.phase != GamePhase.results || server.phase != GamePhase.results) {
      return;
    }
    if (current.outcome == null) _loadOutcomeSoon();
    if (_loop != null) return;
    if (beat.movedOn && !_playingAgain && !_beatMovedAsked) {
      _beatMovedAsked = true;
      _invalidateTable();
    }
  }

  /// The stage the seat told while a read of `/me/` was out ([_compareTable]).
  int? _tableAhead;

  /// This phone is still behind the beat heard while a read was out, as that
  /// read comes back: another is due.
  bool get _behindBeat => _behind(_beatAhead);
  bool get _behindTable => _behind(_tableAhead);

  bool _behind(int? at) => at != null && at > state.requireValue.server.place;

  /// The table heard the game end: its results with it (`game_results`
  /// carries them; a line that opens on a phone without them brings it too,
  /// [GamePlace]), and a read of them still to come is not made; else, at the
  /// results with none, they are read.
  void _results(GameOutcome? results) {
    final current = state.requireValue;
    if (current.outcome != null) return;
    if (results != null) {
      _outcomeTimer?.cancel();
      _outcomeTimer = null;
      _update((s) => s.copyWith(outcome: results, outcomeFailing: false));
    } else if (current.server.phase == GamePhase.results) {
      _loadOutcomeSoon();
    }
  }

  /// `/me/table/` and `/me/` agree on the game's phase. When the table is
  /// ahead, `/me/` is read again (once per mismatch; with a read of it out,
  /// after that one, unless this phone has caught up by then). When `/me/` is ahead (a
  /// stage changed: the server said so), the table is where the game is now,
  /// and nothing is asked ([MyTable.inGameAt]: a game at its results is a
  /// finished table). Unless a read of the seat is out: it was asked because
  /// the seat may have moved on further (the app back, the socket back), so
  /// it is asked again now rather than dropped by a seat put from `/me/`
  /// (`docs/dev/models/phone/seat/`, run `seat_drop`).
  void _compareTable(MyTable? table, {GameMe? me}) {
    final own = me ?? state.value?.server;
    if (table == null || own == null || table.gameId != gameId) return;
    final phase = table.gamePhase ?? GamePhase.night;
    final at = '${own.stage}|${phase.server}';
    if (phase.index > own.phase.index && _meAskedAt != at) {
      _meAskedAt = at;
      if (_loop == null) {
        unawaited(refresh());
      } else {
        _tableAhead = GameMe.placeOf(phase, 0);
      }
    } else if (own.phase.index > phase.index && _tableAskedAt != at) {
      final viewer = _viewer;
      if (!_named || viewer == null) return;
      _tableAskedAt = at;
      if (ref.read(myTableProvider).isLoading) return askWhere(ref);
      seatFromServer(ref, viewer, table.inGameAt(own.phase));
    }
  }

  int? get _viewer => _playerOf(ref.read(authProvider));

  /// The socket opening or coming back, and resume: anything may have
  /// happened, the end board's marks too (their events are not sent again).
  void _healEverything({bool table = true}) {
    if (table) _invalidateTable();
    unawaited(refresh());
    _reloadOutcome();
  }

  Timer? _slowReconnect;

  void _onConnection(WebSocketConnectionState? connection) {
    if (connection != WebSocketConnectionState.connecting) {
      _slowReconnect?.cancel();
    }
    // A fast repair only reads once it opens. If the replacement handshake stalls,
    // read once over HTTP so this phone can still see the vote or reveal.
    if (connection == WebSocketConnectionState.disconnected &&
        !_wasDisconnected) {
      _slowReconnect = Timer(HealTiming.slowReconnect, () {
        _healEverything(table: !_reopenedOnResume);
      });
    }
    ref
        .read(socketHealthProvider)
        .report(
          SocketHealth.game(gameId),
          up: connection == WebSocketConnectionState.connected,
        );
    if (connection != WebSocketConnectionState.connected) {
      _actions.disconnect();
    }
    switch (connection) {
      case WebSocketConnectionState.connected when _wasDisconnected:
        _wasDisconnected = false;
        // Up for the first time too: nothing said before it listened was
        // heard. (After a seat from an event, this read confirms it.) Back
        // from a reopen the app's resume asked for: that resume reads the
        // table itself, so only `/me/` is read here.
        _healEverything(table: !_reopenedOnResume);
        _lineIsBack();
        _reopenedOnResume = false;
      case WebSocketConnectionState.disconnected ||
          WebSocketConnectionState.reconnecting:
        _wasDisconnected = readOnDrop(connection!, _healEverything);
      default:
    }
  }

  void _onMessage(dynamic message) {
    final GameEvent event;
    try {
      event = GameEvent.parse(message);
    } catch (e) {
      // A malformed event: the next fetch is the truth.
      logger.w('LiveGame: unreadable event', error: e);
      unawaited(refresh());
      return;
    }
    apply(event);
    if (event is! ActionFrame) _lineHeard();
    if (ref.mounted) ref.read(socketHealthProvider).spoke();
  }

  /// One socket event (public for tests that drive events directly).
  void apply(GameEvent event) {
    if (event is ActionFrame) {
      final offered = _actions.receive(
        event.data,
        () => ref.read(gameWebSocketProvider(gameId)),
      );
      if (event.data['type'] == 'actions') {
        ref.read(gameWebSocketProvider(gameId))?.probeWhenQuiet =
            _actions.available && state.value?.server.phase == GamePhase.voting;
      }
      if (offered) _lineIsBack(sure: true);
      return;
    }
    // Play again says where this phone sits: back at the table, at once.
    if (event is TableMovedEvent && _seatBackAtTable()) return;
    if (event is OwnViewEvent && _acceptView(event.me)) return;
    if (state.value == null) {
      // The first fetch is out (or failed): it may predate this. (A beat as
      // the socket opens says nothing that read will not.)
      if (event is! IgnoredEvent && event is! BeatEvent) unawaited(refresh());
      return;
    }
    switch (event) {
      case BeatEvent():
        _beatSays(event);
      case ProgressEvent(:final progress):
        final current = state.requireValue.server;
        if (_loop != null || current.progress?.stage != progress.stage) {
          unawaited(refresh());
        } else if (_game.me.progress == current.progress) {
          // Nothing of this phone's own is counted on top: the count is
          // the server's, as it says.
          _update((s) => s.copyWith(server: current.withProgress(progress)));
        } else if (_countOnItsWay) {
          // This phone's own ready or lock is out: whether this count holds
          // it is not known yet. Its answer carries the count it made; the
          // two compared, nothing is read when they agree (its own event).
          _heldProgress = progress;
        } else {
          // Counted here on a tap the server's answer did not confirm.
          unawaited(refresh());
        }
      case PresenceEvent(:final playerId, :final connected):
        _update(
          (s) => s.copyWith(presence: {...s.presence, playerId: connected}),
        );
      case HostEvent(:final change):
        _update(
          (s) => s.copyWith(
            server: s.server.withHost(change.hostId),
            hostNotice: change,
          ),
        );
        _invalidateTable(); // its is_host
        if (_loop != null) unawaited(refresh());
      case RefetchEvent(:final type, :final place, :final results):
        // Its own view came first, in the same batch: read only when this
        // phone is behind the stage the table hears of (an older server, or
        // the view lost). The seat is not asked: the table is where it was.
        if (state.requireValue.server.place < place) unawaited(refresh());
        if (type == 'game_results') _results(results);
      case MarkEvent():
        // Held results only: results read later carry the mark already.
        _update(
          (s) => switch (s.outcome) {
            final outcome? => s.copyWith(
              outcome: outcome.withMarks(event.on(outcome.marks)),
            ),
            null => s,
          },
        );
      case TableMovedEvent() when _playingAgain:
        // This phone's own play again is out: its answer seats it. Should
        // it not come, the table is read then ([playAgain]).
        _movedWhilePlaying = true;
      case TableMovedEvent():
        _invalidateTable();
        unawaited(refresh());
      case OwnViewEvent(): // not this phone's
      case ActionFrame(): // handled before any view is needed
      case IgnoredEvent():
    }
  }

  /// `play_again`: the table is waiting again, and `/me/table/` would say
  /// so (this game still its newest, at its results). That seat is put
  /// ([seatFromServer]: no read) and 02 follows from the event itself; its
  /// lobby is read as it opens. Only where play again comes from: the end
  /// board of this game (`/me/table/` names it, finished), which stands
  /// before the first `/me/` answers too, so nothing here reads the game.
  /// Anywhere else this phone is behind (it missed the end: read, never
  /// guess), and while its own play again is out its answer seats it, with
  /// the lobby: false, and the table is read as for any event.
  /// A deal heard first on the table's lobby (a guest's end board holds it)
  /// makes this play again old news: the deal has seated the phone, and
  /// nothing moves it back.
  bool _seatBackAtTable() {
    if (_playingAgain || !_named) return false;
    final table = ref.read(myTableProvider).value;
    if (table == null) return false;
    final lobby = lobbyProvider(table.lobbyCode);
    if (ref.read(lobby.exists)) {
      final started = ref.read(lobby).value?.startedGameId;
      if (started != null && started != gameId) return true;
    }
    final viewer = _viewer;
    if (table.status != TableStatus.finished || viewer == null) return false;
    seatFromServer(ref, viewer, table.backToWaiting());
    return true;
  }
}
