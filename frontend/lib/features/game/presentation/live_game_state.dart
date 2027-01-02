part of 'live_game.dart';

/// A game as this phone holds it: the server's last `/me/`,
/// the taps it has not seen yet ([outbox]), and the results once over.
@immutable
class LiveGame {
  LiveGame._({
    required this.server,
    required this.outbox,
    this.outcome,
    this.presence = const {},
    this.hostNotice,
    this.tableClosed = false,
    this.fetchFailing = false,
    this.outcomeFailing = false,
    this.againTap,
  });

  /// The last `/me/` the server sent.
  final GameMe server;

  /// This phone's taps in flight, unsent or confirming.
  final Outbox outbox;

  /// `GET .../results/`, fetched (and fetched again until it loads) once the
  /// game is in the results.
  final GameOutcome? outcome;

  /// Who has a phone connected (public), from `player_presence`.
  final Map<int, bool> presence;

  /// The table shows game changes but has no connection indicators.
  /// Keep presence on the original state for everyone who needs it.
  LiveGame get forTable =>
      presence.isEmpty ? this : copyWith(presence: const {});

  /// The latest host change, for the quiet line about it (until cleared).
  final HostChange? hostNotice;

  /// The game (its table) is gone: the last fetch was answered 404.
  final bool tableClosed;

  /// The last `/me/` fetch got no answer (it is being made again): with the
  /// socket down, this phone is offline (`BannerCopy.offline`). A socket
  /// refused while fetches work is not shown.
  final bool fetchFailing;

  /// The last results fetch failed (it is being made again, with backoff):
  /// The end board waits (`EndWaiting`) until [outcome] arrives.
  final bool outcomeFailing;

  /// This phone's own "Play again" mark as tapped, shown before the server
  /// has it ([LiveGameNotifier.setAgain]); null once it has answered.
  final bool? againTap;

  /// Where this phone is, for its socket's address ([GamePlace]); null: at
  /// the results without them, so the server is asked to send them.
  String? get placeName => server.phase == GamePhase.results && outcome == null
      ? null
      : server.placeName;

  /// The end board's marks: the results' with this phone's own tap on them.
  EndMarks marksFor(int viewerId) {
    final marks = outcome?.marks ?? EndMarks.none;
    final tap = againTap;
    return tap == null ? marks : marks.withAgain(viewerId, tap);
  }

  /// `/me/` with this phone's taps on it, landed or not: what it asked for (a
  /// name picked). What says ready, voted or chosen is [settledMe]'s, on the
  /// answer, never on the tap.
  // Both inputs are immutable. Share each projection across readers of
  // this snapshot only. A new tap or server update creates a new LiveGame.
  late final GameMe me = outbox.on(server);

  /// [me] with only what the server has for ready and vote: a tap still on
  /// its way, or lost, is not in it (nor in its count). For a screen that
  /// shows "done" only once it is.
  late final GameMe settledMe = outbox.settledOn(server);

  /// How far this phone's latest tap of [lane] has come in this stage.
  TapState tapOf(OutboxLane lane) => outbox.stateOf(lane, server);

  /// The taps whose answer never came and that wait for "Try again"
  /// ([LiveGameNotifier.retry]); the board shows its own for a
  /// choose. The results ack and a tapped card, which nobody is told of, are
  /// not listed.
  Set<OutboxLane> get unsent =>
      outbox.unsent.difference(const {OutboxLane.ack, OutboxLane.pick});

  /// The server holds this turn's cards as [me] shows them, so far as this
  /// phone knows: they count when the turn's time runs out. Not once they were
  /// refused or dropped, until a `/me/` read after that says what it holds.
  bool get pickHeld =>
      me.prompt?.picks != null &&
      switch (tapOf(OutboxLane.pick)) {
        TapState.none || TapState.landed => true,
        _ => false,
      };

  /// The same game as this phone holds it: the same `/me/` ([GameMe.==]),
  /// taps, results, phones and flags. A fetch, a retry or an event that
  /// brings nothing new is not a new state ([LiveGameNotifier._set]), so a
  /// screen at rest is not drawn again by a poll of an unchanged `/me/`.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LiveGame &&
          other.server == server &&
          other.outbox == outbox &&
          other.outcome == outcome &&
          other.outcome?.marks == outcome?.marks &&
          mapEquals(other.presence, presence) &&
          other.hostNotice == hostNotice &&
          other.tableClosed == tableClosed &&
          other.fetchFailing == fetchFailing &&
          other.outcomeFailing == outcomeFailing &&
          other.againTap == againTap;

  @override
  int get hashCode => Object.hash(
    server,
    outbox,
    outcome,
    outcome?.marks,
    Object.hashAllUnordered(presence.entries.map((e) => (e.key, e.value))),
    hostNotice,
    tableClosed,
    fetchFailing,
    outcomeFailing,
    againTap,
  );

  LiveGame copyWith({
    GameMe? server,
    Outbox? outbox,
    GameOutcome? outcome,
    Map<int, bool>? presence,
    HostChange? hostNotice,
    bool clearHostNotice = false,
    bool? tableClosed,
    bool? fetchFailing,
    bool? outcomeFailing,
    bool? againTap,
    bool clearAgainTap = false,
  }) => LiveGame._(
    server: server ?? this.server,
    outbox: outbox ?? this.outbox,
    outcome: outcome ?? this.outcome,
    presence: presence ?? this.presence,
    hostNotice: clearHostNotice ? null : hostNotice ?? this.hostNotice,
    tableClosed: tableClosed ?? this.tableClosed,
    fetchFailing: fetchFailing ?? this.fetchFailing,
    outcomeFailing: outcomeFailing ?? this.outcomeFailing,
    againTap: clearAgainTap ? null : againTap ?? this.againTap,
  );
}
