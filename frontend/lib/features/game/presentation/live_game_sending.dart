part of 'live_game.dart';

/// Sends this phone's taps, through the [Outbox], until the server has them
/// ([TapSending]): one mechanism for every lane.
mixin _LiveGameSending on _$LiveGameNotifier {
  // What this half uses of the reading half, defined in [LiveGameNotifier].
  GameService get _service;
  HealTiming get _timing;
  LiveGame get _game;
  void _update(LiveGame Function(LiveGame) change);
  void _setOutbox(Outbox outbox);
  Future<void> refresh();
  abstract int _sentFetches;
  abstract int? _acked;

  /// A count heard while this phone's own ready or lock was out
  /// (`_countOnItsWay`): its answer settles it ([_settleHeard]).
  StageProgress? _heldProgress;

  ServerClock get _serverClock;
  Duration _untilServer(DateTime time);

  /// How many `/me/` this phone has applied (read or told): a tap's answer
  /// counts for the held count only if none was applied since it left.
  int _viewsApplied = 0;

  /// This phone was not there as the stage it is at opened: it slept, showed
  /// another app or was offline, and heard of the stage once it had stood a
  /// while. One failed or slow read at the table is no absence.
  bool get missedOpening => _missedOpening;
  var _missedOpening = false;
  var _asleep = false;

  void wentAway() => _asleep = true;

  /// Told before anything heard since is read: the clock counts the sleep.
  void cameBack() {
    _asleep = false;
    _serverClock.cameBack();
  }

  /// [me] is taken in, after [last] (null: the first). [told]: on the socket.
  void _viewTaken(GameMe me, LiveGame? last, {bool told = false}) {
    _viewsApplied++;
    if (last == null || me.phase == last.server.phase) return;
    final opened = me.stageStartedAt;
    _missedOpening =
        _asleep ||
        (opened == null
            // Untimed, the server says no time: heard by a read after a
            // failed one, it was found, not seen.
            ? last.fetchFailing && !told
            : _untilServer(opened) < -GameMe.missesOpening);
  }

  final _actions = SocketActions();

  /// The sending of each lane's current tap, while it has no answer.
  final _sendings = <OutboxLane, TapSending>{};

  /// For each lane, how many `/me/` had been sent when its newest sending
  /// left: an answer to a later one says the line is up.
  final _readsBefore = <OutboxLane, int>{};

  /// The newest tap time sent ([_tapTime]).
  int _lastAsked = 0;

  /// The newest tap time the server answered it holds (`newest`): another
  /// phone of this player's, its clock ahead.
  int _newestHeld = 0;

  /// When a tap was made, by the phone's clock, always above the one before
  /// it (contract, section 9): with it a late copy of an older tap cannot
  /// land over a newer one.
  int _tapTime() => _lastAsked = math.max(
    ref.read(clockProvider)().millisecondsSinceEpoch,
    _lastAsked + 1,
  );

  /// Nothing of the tapped cards is sent or waited for any more. What the
  /// server holds of them is not known until a `/me/` read from now on says
  /// it ([LiveGame.pickHeld]).
  void _dropPicks() {
    _sendings.remove(OutboxLane.pick)?.drop(DeclineReason.replaced);
    final last = _game.outbox.shown(OutboxLane.pick);
    final box = _game.outbox.without(OutboxLane.pick);
    final told = _game.server.prompt?.picks != null;
    _setOutbox(last != null && told ? box.withCurrent(_notStored(last)) : box);
  }

  /// Sends [request] for [lane] now, or queues it as the latest behind the
  /// one in flight (replacing an older queued tap) until that one is answered
  /// or stuck; at once if it never [waits]. A new tap takes the place of any
  /// other of its lane.
  Future<TapOutcome> _submit(
    OutboxLane lane,
    String key,
    StageRequest request, {
    bool waits = true,
  }) async {
    final item = OutboxItem(
      id: ref.read(gamePlaceProvider(gameId)).nextTapId(),
      lane: lane,
      key: key,
      request: request,
      asked: switch (request) {
        PickRequest() || ReadyRequest() || VoteRequest() => _tapTime(),
        ChooseRequest() || AckRequest() => null,
      },
      leg: Leg.queued,
    );
    final box = _game.outbox;
    // Every explicit vote carries the target and a newer tap time. A
    // delayed pick cannot undo a lock and an older lock cannot undo a
    // newer one, even when the socket and HTTP requests cross.
    final confirms = request is VoteRequest && request.lock;
    if (waits &&
        !confirms &&
        box.current(lane)?.leg == Leg.inFlight &&
        !(_sendings[lane]?.stuck ?? true)) {
      _setOutbox(box.withQueued(item));
      return const Queued();
    }
    return _start(item);
  }

  /// [tap] goes out as its lane's one tap. [onSign]: the line is just back.
  Future<TapOutcome> _start(OutboxItem tap, {bool onSign = false}) {
    final lane = tap.lane;
    final before = _sendings.remove(lane)?..drop(DeclineReason.replaced);
    _setOutbox(
      _game.outbox
          .withCurrent(tap.copyWith(leg: Leg.inFlight))
          .withoutQueued(lane),
    );
    var asked = tap.asked;
    var raised = asked != null && asked <= _newestHeld;
    if (raised) asked = _tapTime();
    var unread = true;
    // The server takes a tapped card over HTTP alone: its socket refuses any
    // action but a choose, and a refused card would be lost in silence.
    final socket = _actions.available && lane != OutboxLane.pick
        ? _actions
        : null;
    var first = true;
    var triedHttp = false;
    void countVote(VoteRoute route) {
      if (tap.request case VoteRequest(:final lock)) {
        Perf.recorder.voteRoute(route, lock: lock);
      }
    }

    final sending = TapSending(
      socket: socket,
      id: tap.id,
      request: tap.request,
      timing: _timing,
      before: before,
      unanswered: before == null
          ? const []
          : [...before.unanswered, before.request],
      post: () async {
        while (true) {
          final views = _viewsApplied;
          _readsBefore[lane] = _sentFetches;
          final sentAs = asked;
          final viaSocket = first && socket != null;
          final reply = await playerRequest((door) {
            if (viaSocket) {
              countVote(VoteRoute.socket);
              first = false;
              return socket.send(door, tap.id, tap.request, sentAs);
            }
            final firstVoteCopy = !triedHttp && tap.request is VoteRequest;
            if (!triedHttp) {
              triedHttp = true;
              countVote(socket == null ? VoteRoute.http : VoteRoute.fallback);
            }
            // The socket may still answer before the HTTP copy. Both
            // carry the same vote. The first definitive answer ends the tap.
            if (tap.request is! VoteRequest) socket?.cancel(tap.id);
            final copy = _service.send(
              door,
              gameId,
              tap.request,
              asked: sentAs,
            );
            if (firstVoteCopy) socket?.probeAfterVote(tap.id);
            return copy;
          });
          if (tap.request case final VoteRequest vote
              when reply.answer == ChooseAnswer.taken &&
                  !vote.accepts(reply.body, viaSocket: viaSocket)) {
            // Replay a broken socket answer via HTTP. If HTTP cannot
            // confirm the tap either, reconcile with the private view.
            return StageReply(
              viaSocket ? ChooseAnswer.notSent : ChooseAnswer.stale,
            );
          }
          if (viaSocket && reply.answer == ChooseAnswer.taken) {
            countVote(VoteRoute.accepted);
          }
          unread = views == _viewsApplied;
          final newest = reply.newest;
          if (newest == null || _sendings[lane]?.id != tap.id) return reply;
          // A copy from before the tap time was raised: its stale answer says
          // nothing of the tap, which goes again as raised.
          if (sentAs != asked) continue;
          _newestHeld = math.max(_newestHeld, newest);
          _lastAsked = math.max(_lastAsked, newest);
          // Only the newest tapped cards go again: those waiting, if any.
          final waits =
              lane == OutboxLane.pick && _game.outbox.queued(lane) != null;
          if (raised || waits) return reply;
          // This tap is this phone's newest, so what the server holds came
          // from another phone of this player's, its clock ahead.
          raised = true;
          asked = ++_lastAsked;
        }
      },
      onAnswer: (reply) => _answered(tap, reply, unread: unread),
      onLost: (lost) => _lost(lane, lost: lost),
      onStuck: () => _next(lane),
    );
    _sendings[lane] = sending;
    sending.start(onSign: onSign);
    return sending.outcome;
  }

  /// The server's answer to [item], its lane's current tap. [unread]: no
  /// `/me/` was applied since the copy it answers left.
  void _answered(OutboxItem item, StageReply reply, {required bool unread}) {
    _sendings.remove(item.lane);
    if (!ref.mounted) return;
    if (item.lane == OutboxLane.pick) return _pickAnswered(item, reply);
    final box = _game.outbox;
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
        final counted = unread ? _stored(item, reply.body) : null;
        final heard = _settleHeard(item.lane);
        if (turnFollows ||
            _echoDiffers(item.request, reply.body) ||
            (heard != null && heard != counted)) {
          unawaited(refresh());
        }
        if (item.request case AckRequest(:final seen)) {
          _acked = math.max(_acked ?? 0, seen);
        }
      case ChooseAnswer.already:
        // Shown until the fetch lands, so the tap does not flicker off first.
        _setOutbox(box.withCurrent(_confirming(item)));
        unawaited(refresh());
      case ChooseAnswer.stale:
        _setOutbox(box.withCurrent(_notStored(item)));
        _settleHeard(item.lane);
        unawaited(refresh());
      case ChooseAnswer.refused:
        _setOutbox(box.withoutCurrent(item.lane));
        if (_settleHeard(item.lane) != null) unawaited(refresh());
      case ChooseAnswer.notSent:
        assert(false, 'no answer is not an answer');
    }
    _next(item.lane);
  }

  /// The answer to a tapped card. Nothing is said or read for one refused:
  /// Choose stands as it did. The next tap is sent as ever: refused or not,
  /// the server may still hold an older one.
  void _pickAnswered(OutboxItem item, StageReply reply) {
    final taken = reply.answer == ChooseAnswer.taken;
    _setOutbox(
      _game.outbox.withCurrent(taken ? _confirming(item) : _notStored(item)),
    );
    _next(item.lane);
  }

  /// [lane]'s tap has become lost, or is being sent again since.
  void _lost(OutboxLane lane, {required bool lost}) {
    if (!ref.mounted) return;
    final item = _game.outbox.current(lane);
    if (item == null) return;
    _setOutbox(
      _game.outbox.withCurrent(
        item.copyWith(leg: lost ? Leg.unsent : Leg.inFlight),
      ),
    );
    if (lost && _settleHeard(lane) != null) unawaited(refresh());
  }

  /// What a taken ready or lock's [body] says the server stored, put on the
  /// held `/me/` with the count the table was sent ([GameMe.withStored]), and
  /// that count; null when the answer carries none (an older server, a
  /// pick) or the stage has moved on. The tap stays shown, confirming, so an
  /// older read that lands later cannot take it off the screen. Only if no
  /// `/me/` was applied since the tap left: one that was may hold a newer
  /// count than this answer; the next count settles it then.
  StageProgress? _stored(OutboxItem item, Map<String, dynamic>? body) {
    final server = _game.server;
    final raw = body?['progress'];
    if (raw is! Map || server.stage != item.key) return null;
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

  OutboxItem _notStored(OutboxItem item) =>
      item.copyWith(leg: Leg.notStored, confirmAfter: _sentFetches + 1);

  /// The queued tap of [lane] goes out once the one before it is answered or
  /// stuck; one asking for what was just confirmed is not sent again.
  void _next(OutboxLane lane, {bool onSign = false}) {
    if (!ref.mounted || state.value == null) return;
    final box = _game.outbox;
    final queued = box.queued(lane);
    if (queued == null) return;
    final sending = _sendings[lane];
    if (sending != null && !sending.stuck && !onSign) return;
    final current = box.current(lane);
    if (current?.leg == Leg.confirming && current!.request == queued.request) {
      _setOutbox(box.withoutQueued(lane));
      return;
    }
    unawaited(_start(queued, onSign: onSign));
  }

  static bool _echoDiffers(StageRequest request, Map<String, dynamic>? body) =>
      switch (request) {
        ReadyRequest(:final ready) =>
          body != null && body.containsKey('ready') && body['ready'] != ready,
        _ => false,
      };

  /// Whether `/me/` [server] shows [request] already stored.
  static bool _landed(StageRequest request, GameMe server) => switch (request) {
    ChooseRequest(:final stage, :final chosen) =>
      server.prompt?.stage == stage && server.prompt!.chosen > chosen,
    PickRequest(:final stage, :final chosen, :final picks) =>
      server.prompt?.stage == stage &&
          server.prompt!.chosen == chosen &&
          listEquals(server.prompt!.picks, picks),
    ReadyRequest(:final ready) => server.ready == ready,
    VoteRequest(:final targetId, :final lock) =>
      server.myVote == MyVote.local(targetId, locked: lock),
    AckRequest(:final seen) => server.nightResultsSeen >= seen,
  };

  /// [box] after the `/me/` [me] was applied to it: a tap of a stage that is
  /// over is not sent again, and one that [me] shows stored has landed.
  /// [me] proves nothing while an older tap of the lane could still be what
  /// it shows, or could still undo it.
  Outbox _afterRead(Outbox box, GameMe me) {
    var left = box;
    for (final MapEntry(key: lane, value: sending) in [..._sendings.entries]) {
      if (left.current(lane)?.id != sending.id) {
        _sendings.remove(lane);
        // The Doppelganger's copy, stored, opens a new turn of its stage. No
        // other request can be read once its stage is over.
        if (sending.request case final ChooseRequest choose
            when _landed(choose, me)) {
          sending.stored();
        }
        sending.drop(DeclineReason.notThisStage);
      } else if (left.beneath(lane) == null &&
          !sending.mayBeUndone &&
          _landed(sending.request, me)) {
        left = left.withoutCurrent(lane);
        _sendings.remove(lane);
        sending.landed();
      }
    }
    return left;
  }

  /// The phone is on a network again, or its socket opened
  /// ([TapSending.lineIsBack]): every tap without an answer goes again, a
  /// waiting one in the place of the one before it.
  void _lineIsBack({bool sure = false}) {
    if (!ref.mounted || state.value == null) return;
    for (final lane in OutboxLane.values) {
      final sending = _sendings[lane];
      if (_game.outbox.queued(lane) != null) {
        _next(lane, onSign: true);
      } else {
        sending?.lineIsBack(sure: sure);
      }
    }
  }

  /// The server was heard ([TapSending.heard]): an event, or the answer to
  /// `/me/` number [read].
  void _lineHeard({int? read}) {
    for (final MapEntry(key: lane, value: sending) in [..._sendings.entries]) {
      if (read != null && read <= (_readsBefore[lane] ?? 0)) continue;
      sending.heard();
    }
  }

  /// The game is gone, or this notifier is: nothing is sent any more.
  void _stopSending() {
    for (final sending in _sendings.values) {
      sending.drop(DeclineReason.notThisStage);
    }
    _sendings.clear();
  }

  void _dropTaps() {
    _actions.playerChanged();
    _stopSending();
    if (state.value != null) _setOutbox(Outbox.empty);
  }

  bool _isLost(OutboxLane lane, StageRequest request) {
    final shown = _game.outbox.shown(lane);
    return shown?.leg == Leg.unsent && shown?.request == request;
  }

  /// "Try again" for [lane]: the ORIGINAL request goes again at once, and
  /// `/me/` is read beside it. Pressed as it goes again by itself, that
  /// sending is followed. An unsent tap of an ended stage is gone.
  Future<TapOutcome> retry(OutboxLane lane) async {
    final item = state.value?.outbox.current(lane);
    final sending = _sendings[lane];
    if (item == null || sending == null || !sending.wasLost) {
      return const Declined(DeclineReason.nothingToRetry);
    }
    if (item.leg != Leg.unsent) return sending.outcome;
    final outcome = sending.tryAgain();
    unawaited(refresh());
    return outcome;
  }
}
