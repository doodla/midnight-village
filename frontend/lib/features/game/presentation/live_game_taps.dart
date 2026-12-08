part of 'live_game.dart';

/// The taps this phone sends, through the outbox: the half of
/// [LiveGameNotifier] that goes out (the other half, in live_game.dart, is
/// what comes in: fetches, events, healing). One class in two files, so each
/// can be read whole.
mixin _LiveGameTaps on _$LiveGameNotifier {
  // What this half uses of the other, defined in [LiveGameNotifier].
  GameService get _service;
  HealTiming get _timing;
  LiveGame get _game;
  bool get _named;
  void _update(LiveGame Function(LiveGame) change);
  void _setOutbox(Outbox outbox);
  Future<void> refresh();
  abstract Timer? _healTimer;
  abstract Timer? _retryTimer;
  abstract Timer? _ackTimer;
  abstract int _failedAcks;
  abstract int _sentFetches;
  abstract int _ids;
  abstract int? _acked;

  /// A count heard while this phone's own ready or lock was out
  /// (`_countOnItsWay`): its answer settles it ([_settleHeard]).
  StageProgress? _heldProgress;

  /// How many `/me/` this phone has applied (read or told): a tap's answer
  /// counts for the held count only if none was applied since it left.
  int _viewsApplied = 0;

  /// For each tap out: how many `/me/` had been applied when it left.
  final _sentWith = <int, int>{};

  /// This phone's own play again is on its way: its answer seats the phone
  /// with the table's lobby ([playAgain]), so the `play_again` event that
  /// may come first reads `/me/table/` as before instead of seating it.
  bool _playingAgain = false;

  /// `play_again` was heard while this phone's own play again was out.
  bool _movedWhilePlaying = false;

  // ---------------------------------------------------------------------------
  // Taps out, through the outbox.
  // ---------------------------------------------------------------------------

  /// Sends [request] for [lane] now, or queues it as the latest behind the
  /// one in flight (replacing an older queued tap). A new tap supersedes an
  /// unsent or confirming one of its lane.
  Future<TapOutcome> _submit(
    OutboxLane lane,
    String key,
    StageRequest request,
  ) async {
    final box = _game.outbox;
    if (box.current(lane)?.leg == Leg.inFlight) {
      _setOutbox(
        box.withQueued(
          OutboxItem(
            id: ++_ids,
            lane: lane,
            key: key,
            request: request,
            leg: Leg.queued,
          ),
        ),
      );
      return const Queued();
    }
    final item = OutboxItem(
      id: ++_ids,
      lane: lane,
      key: key,
      request: request,
      leg: Leg.inFlight,
    );
    _setOutbox(box.withCurrent(item).withoutQueued(lane));
    return Answered(await _send(item));
  }

  Future<StageAnswer> _send(OutboxItem item) async {
    _sentWith[item.id] = _viewsApplied;
    final reply = await playerRequest(
      (door) => _service.send(door, gameId, item.request),
    );
    if (!ref.mounted) return reply.answer;
    final box = _game.outbox;
    if (box.current(item.lane)?.id != item.id) {
      // Its stage or turn ended while it was out: the answer changes nothing.
      _sentWith.remove(item.id);
      _next(item.lane);
      return reply.answer;
    }
    switch (reply.answer) {
      case ChooseAnswer.taken:
        // A taken choose's answer is this phone's results as `/me/` lists
        // them now, held with the tap until a later `/me/` lists them
        // (contract, section 5). `/me/` is read only when the answer says
        // another turn follows (the Doppelganger's follow-up arrives that
        // way), or when an older server answered with its status alone. A
        // ready or a pick whose echo differs fetches too.
        final learned = item.lane == OutboxLane.choose ? reply.learned : null;
        _setOutbox(
          box.withCurrent(
            _confirming(item).copyWith(learned: learned?.results),
          ),
        );
        final turnFollows =
            item.lane == OutboxLane.choose &&
            (learned == null || learned.choosesLeft > 0);
        // A ready or a lock: the answer says what was stored and the count
        // the table was sent, put on the held `/me/` (nothing is read). A
        // count heard while it was out is read again only when it differs.
        final counted = _stored(item, reply.body);
        final heard = _settleHeard(item.lane);
        if (turnFollows ||
            _echoDiffers(item.request, reply.body) ||
            (heard != null && heard != counted)) {
          unawaited(refresh());
        }
      case ChooseAnswer.stale:
        // Shown until the fetch lands, so the tap does not flicker off first.
        _setOutbox(box.withCurrent(_confirming(item)));
        _settleHeard(item.lane);
        unawaited(refresh());
      case ChooseAnswer.refused:
        _setOutbox(box.withoutCurrent(item.lane));
        if (_settleHeard(item.lane) != null) unawaited(refresh());
      case ChooseAnswer.notSent:
        _setOutbox(box.withCurrent(item.copyWith(leg: Leg.unsent)));
        if (_settleHeard(item.lane) != null) unawaited(refresh());
        // The ack has no "Try again": it is sent again by itself.
        if (item.lane == OutboxLane.ack) {
          _ackTimer?.cancel();
          _ackTimer = Timer(
            _timing.retryAfter(_failedAcks++),
            () => unawaited(retry(OutboxLane.ack)),
          );
        }
    }
    if (item.request case AckRequest(
      :final seen,
    ) when reply.answer == ChooseAnswer.taken) {
      _acked = math.max(_acked ?? 0, seen);
      _failedAcks = 0;
    }
    _sentWith.remove(item.id);
    _next(item.lane);
    return reply.answer;
  }

  /// What a taken ready or lock's [body] says the server stored, put on the
  /// held `/me/` with the count the table was sent ([GameMe.withStored]), and
  /// that count; null when the answer carries none (an older server, a
  /// pick) or the stage has moved on. The tap stays shown, confirming, so an
  /// older read that lands later cannot take it off the screen.
  StageProgress? _stored(OutboxItem item, Map<String, dynamic>? body) {
    final server = _game.server;
    final raw = body?['progress'];
    // Only if no /me/ was applied since the tap left: one that was (a read, a
    // view) may hold a newer count than this answer; the tap then stays as it
    // was shown, confirming, and the next count settles it.
    final unchanged = _sentWith.remove(item.id) == _viewsApplied;
    if (raw is! Map || server.stage != item.key || !unchanged) return null;
    final progress = StageProgress.fromJson(raw.cast<String, dynamic>());
    final stored = switch (item.request) {
      ReadyRequest(:final ready) when body!['ready'] == ready =>
        server.withStored(ready: ready, progress: progress),
      VoteRequest(:final targetId, lock: true)
          when body!['target_player_id'] == targetId &&
              body['locked'] == true =>
        server.withStored(
          vote: MyVote.local(targetId, locked: true),
          progress: progress,
        ),
      _ => null,
    };
    if (stored == null) return null;
    _update((s) => s.copyWith(server: stored));
    return progress;
  }

  /// The count heard while a tap of [lane] was out ([_heldProgress]), taken:
  /// its answer settles it. Null for a lane that moves no count.
  StageProgress? _settleHeard(OutboxLane lane) {
    if (lane != OutboxLane.ready && lane != OutboxLane.vote) return null;
    final heard = _heldProgress;
    _heldProgress = null;
    return heard;
  }

  OutboxItem _confirming(OutboxItem item) =>
      item.copyWith(leg: Leg.confirming, confirmAfter: _sentFetches + 1);

  /// The queued tap of [lane] goes out once nothing of its lane is in
  /// flight; one asking for what was just confirmed is not sent again.
  void _next(OutboxLane lane) {
    if (!ref.mounted || state.value == null) return;
    final box = _game.outbox;
    final queued = box.queued(lane);
    final current = box.current(lane);
    if (queued == null || current?.leg == Leg.inFlight) return;
    if (current?.leg == Leg.confirming && current!.request == queued.request) {
      _setOutbox(box.withoutQueued(lane));
      return;
    }
    final item = queued.copyWith(leg: Leg.inFlight);
    _setOutbox(box.withCurrent(item).withoutQueued(lane));
    unawaited(_send(item));
  }

  static bool _echoDiffers(StageRequest request, Map<String, dynamic>? body) =>
      switch (request) {
        ReadyRequest(:final ready) =>
          body != null && body.containsKey('ready') && body['ready'] != ready,
        VoteRequest(:final targetId) =>
          body != null &&
              body.containsKey('target_player_id') &&
              body['target_player_id'] != targetId,
        _ => false,
      };

  /// Whether `/me/` [server] shows [request] already stored.
  static bool _landed(StageRequest request, GameMe server) => switch (request) {
    ChooseRequest(:final stage, :final chosen) =>
      server.prompt?.stage == stage && server.prompt!.chosen > chosen,
    ReadyRequest(:final ready) => server.ready == ready,
    VoteRequest(:final targetId, :final lock) =>
      server.myVote == MyVote.local(targetId, locked: lock),
    AckRequest(:final seen) => server.nightResultsSeen >= seen,
  };

  /// "Try again" for [lane]: `/me/` first; if it shows the lost request
  /// stored, it landed and nothing is sent; otherwise the ORIGINAL request
  /// goes again, unchanged. An unsent tap of an ended stage is gone.
  Future<TapOutcome> retry(OutboxLane lane) async {
    final item = state.value?.outbox.current(lane);
    if (item == null || item.leg != Leg.unsent) {
      return const Declined(DeclineReason.nothingToRetry);
    }
    await refresh();
    if (!ref.mounted || state.value == null) {
      return const Declined(DeclineReason.nothingToRetry);
    }
    final now = _game.outbox.current(lane);
    if (now?.id != item.id || now!.leg != Leg.unsent) {
      return const Declined(DeclineReason.notThisStage);
    }
    if (_landed(item.request, _game.server)) {
      _setOutbox(_game.outbox.withCurrent(_confirming(item)));
      return const Landed();
    }
    final again = item.copyWith(leg: Leg.inFlight);
    _setOutbox(_game.outbox.withCurrent(again));
    return Answered(await _send(again));
  }

  /// The night board's Choose ([NightBoard.onChoose]; give it
  /// `TapOutcome.forBoard`): sends [picks] for the prompt of [stage], once
  /// per turn. A second press while that choose is out or chosen is
  /// declined; after a lost answer it is the board's "Try again".
  Future<TapOutcome> choose(String stage, List<NightPick> picks) async {
    final server = _game.server;
    final prompt = server.prompt;
    if (prompt == null || prompt.stage != stage) {
      unawaited(refresh());
      return const Declined(DeclineReason.notThisStage);
    }
    final key = laneKey(OutboxLane.choose, server)!;
    final current = _game.outbox.current(OutboxLane.choose);
    if (current != null && current.key == key) {
      return current.leg == Leg.unsent
          ? retry(OutboxLane.choose)
          : const Declined(DeclineReason.alreadyChosen);
    }
    if (prompt.used) return const Declined(DeclineReason.alreadyChosen);
    return _submit(OutboxLane.choose, key, ChooseRequest.of(prompt, picks));
  }

  /// 04's "Ready" (true only: looking is one way) and 08's "Ready to vote"
  /// (a toggle; taps in a row go out in order, the latest last).
  Future<TapOutcome> setReady(bool ready) async {
    final server = _game.server;
    final stage = server.stage;
    if (stage == null || server.ready == null) {
      return const Declined(DeclineReason.notThisStage);
    }
    if (server.inLook && !ready) {
      return const Declined(DeclineReason.lookIsFinal);
    }
    if (_game.me.ready == ready) return const Declined(DeclineReason.unchanged);
    return _submit(OutboxLane.ready, stage, ReadyRequest(stage, ready: ready));
  }

  /// 09: a tap on a row picks it (nobody else hears of it); [targetId] null
  /// is no one. Once the vote is given a pick is the screen's own until it
  /// is given, so one sent then is declined.
  Future<TapOutcome> pickVote(int? targetId) => _vote(targetId, lock: false);

  /// 09: "Vote for {name}", or "Change to {name}" once given: it counts,
  /// after any pick still on its way.
  Future<TapOutcome> lockVote(int? targetId) => _vote(targetId, lock: true);

  /// Why a tap on the vote is declined right now (the vote is over), or null
  /// when it would be taken. Read on the tap, so a tap that is declined makes
  /// no tick and no knock.
  DeclineReason? get voteDeclined {
    final server = _game.server;
    if (server.phase != GamePhase.voting || server.stage == null) {
      return DeclineReason.notThisStage;
    }
    return null;
  }

  Future<TapOutcome> _vote(int? targetId, {required bool lock}) async {
    final declined = voteDeclined;
    if (declined != null) return Declined(declined);
    final given = _game.me.myVote;
    if (given != null && given.locked) {
      if (!lock) return const Declined(DeclineReason.locked);
      if (given.targetId == targetId) {
        return const Declined(DeclineReason.unchanged);
      }
    }
    final stage = _game.server.stage!;
    return _submit(
      OutboxLane.vote,
      stage,
      VoteRequest(stage, targetId: targetId, lock: lock),
    );
  }

  /// My night held for the first time this game: acknowledge every night
  /// result `/me/` lists. Every phone sends it once, results or not; whether
  /// it is done is read from `/me/` (`night_results_seen`), so a restart does
  /// not send it again once the server has it. A lost one is sent again by
  /// itself, with backoff.
  Future<TapOutcome> acknowledgeNightResults() async {
    final server = _game.server;
    final count = server.nightResultCount;
    final shown = _game.outbox.shown(OutboxLane.ack)?.request;
    final done =
        (count > 0 && server.nightResultsSeen >= count) ||
        (_acked != null && _acked! >= count) ||
        (shown is AckRequest && shown.seen >= count);
    if (done) return const Declined(DeclineReason.unchanged);
    return _submit(OutboxLane.ack, gameId, AckRequest(count));
  }

  /// Host, at the results: the table goes back to waiting. A table that is
  /// gone (404) is closed, as a fetch answered 404 closes it; a refusal
  /// ([serverAnswered]) says why ([RequestRefused]), never "Not sent."; no
  /// answer reaches the caller as it is. The answer is the table's lobby,
  /// waiting, with this game still its newest: 02 shows it ([LobbySeed]) and
  /// `/me/table/` takes it ([seatFromServer]), so nothing is asked after the
  /// tap.
  Future<void> playAgain() => _atTable((door) async {
    final LobbyState lobby;
    _playingAgain = true;
    try {
      lobby = await ref
          .read(lobbyServiceProvider)
          .playAgain(door, _game.server.lobbyCode);
    } catch (e) {
      // The table moved on (its event said so) but this answer is not there
      // to seat the phone: where it sits is read.
      if (_movedWhilePlaying && ref.mounted) askWhere(ref);
      throw _refused(e, BannerCopy.cannotDeal) ?? e;
    } finally {
      _playingAgain = false;
      _movedWhilePlaying = false;
    }
    if (!ref.mounted) return true;
    // Others may leave before 02's socket listens: read once more then.
    ref.read(lobbySeedProvider).put(lobby, settled: false);
    if (ref.read(authProvider) case AuthAuthenticated(:final user)) {
      final seat = MyTable.seatedAt(
        lobby,
        viewerId: user.id,
        game: (id: gameId, phase: GamePhase.results),
      );
      if (seat != null) {
        seatFromServer(ref, user.id, seat);
        return true;
      }
    }
    return false;
  });

  /// This phone's "Play again" mark is on its way; the latest tap behind it.
  bool _againOut = false;
  bool? _againNext;

  /// A guest's "Play again" on the end board: sets or clears this phone's
  /// mark. It shows at once ([LiveGame.againTap]); taps in a row go out one
  /// at a time, the latest last, and each answer is put on the results'
  /// marks. No answer: the mark goes back to the server's and the caller
  /// hears it (its "Not sent."). A refusal (the game has moved on, the
  /// phone has left) says nothing: where the phone sits is read.
  Future<void> setAgain(bool again) async {
    _update((s) => s.copyWith(againTap: again));
    if (_againOut) {
      _againNext = again;
      return;
    }
    _againOut = true;
    var send = again;
    try {
      while (true) {
        final stored = await playerRequest(
          (door) => ref
              .read(lobbyServiceProvider)
              .setAgain(door, _game.server.lobbyCode, again: send),
        );
        if (!ref.mounted) return;
        final viewer = _game.server.playerId;
        _update(
          (s) => switch (s.outcome) {
            final outcome? => s.copyWith(
              outcome: outcome.withMarks(
                outcome.marks.withAgain(viewer, stored),
              ),
            ),
            null => s,
          },
        );
        final next = _againNext;
        _againNext = null;
        if (next == null || next == stored) break;
        send = next;
      }
      _update((s) => s.copyWith(clearAgainTap: true));
    } catch (e) {
      _againNext = null;
      if (!ref.mounted) return;
      _update((s) => s.copyWith(clearAgainTap: true));
      if (!serverAnswered(e)) rethrow;
      askWhere(ref);
    } finally {
      _againOut = false;
    }
  }

  /// Leaves the table this game was played at (a table already gone: the
  /// same, with "This table has closed." on 01; a phone already off it
  /// counts as left, as at 02).
  Future<void> leaveTable() => _atTable((door) async {
    try {
      await ref
          .read(lobbyServiceProvider)
          .leaveLobby(door, _game.server.lobbyCode);
    } catch (e) {
      if (e is ValidationException && e.code == 'not_in_lobby') return false;
      throw _refused(e, BannerCopy.cannotLeave) ?? e;
    }
    return false;
  });

  /// [error] as the server's refusal with [words] to say (the table's 404
  /// is not one: the table is gone), or null when the phone does not know it
  /// got there.
  static RequestRefused? _refused(Object error, String words) =>
      error is! NotFoundException && serverAnswered(error)
      ? RequestRefused(words)
      : null;

  /// Runs a tap at the game's table. [call] says whether its answer already
  /// put the phone where it sits ([seatFromServer]); else `/me/table/` is
  /// read after it. Read again after a seat was put, it would be asked for
  /// all the same whenever the seat had been taken in between.
  Future<void> _atTable(Future<bool> Function(Door door) call) async {
    try {
      final seated = await playerRequest(call);
      // The tap worked. A screen that has already moved on (the server said
      // so first: this notifier went with it) has nothing left to read, and
      // is no failure.
      if (!ref.mounted || seated) return;
      ref.invalidate(myTableProvider);
    } on NotFoundException {
      if (ref.mounted) _tableGone(tapped: true);
    }
  }

  /// The game's table is gone (404): `/me/table/` is read again, 01
  /// follows (the table screen) and says why. For a game `/me/table/` does
  /// not name ([_named]) and no tap of this phone's: nothing (it stops).
  void _tableGone({bool tapped = false}) {
    if (!tapped && !_named) {
      _retryTimer?.cancel();
      _healTimer?.cancel();
      return;
    }
    askWhere(ref);
    _update((s) => s.copyWith(tableClosed: true));
    ref.read(joinFlowProvider.notifier).tableClosed();
  }
}
