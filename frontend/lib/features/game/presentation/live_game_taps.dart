part of 'live_game.dart';

/// The taps a player makes: what each asks for, and when it is declined.
/// [_LiveGameSending] sends the game's own; what comes in is in
/// live_game.dart and live_game_events.dart. One class in four files, so each
/// can be read whole.
mixin _LiveGameTaps on _$LiveGameNotifier, _LiveGameSending {
  bool get _named;
  abstract Timer? _healTimer;
  abstract Timer? _retryTimer;

  /// This phone's own play again is on its way: its answer seats the phone
  /// with the table's lobby ([playAgain]), so the `play_again` event that
  /// may come first reads `/me/table/` as before instead of seating it.
  bool _playingAgain = false;

  /// `play_again` was heard while this phone's own play again was out.
  bool _movedWhilePlaying = false;

  /// The night board's Choose ([NightBoard.onChoose]; give it
  /// `TapOutcome.forBoard`): sends [picks] for the prompt of [stage], once
  /// per turn. A second press while that choose is out or chosen is
  /// declined; once it has been lost it is the board's "Try again".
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
      return _sendings[OutboxLane.choose]?.wasLost ?? false
          ? retry(OutboxLane.choose)
          : const Declined(DeclineReason.alreadyChosen);
    }
    if (prompt.used) return const Declined(DeclineReason.alreadyChosen);
    return _submit(OutboxLane.choose, key, ChooseRequest.of(prompt, picks));
  }

  /// 04's "Ready" (true only: looking is one way) and 08's "Ready to vote"
  /// (a toggle; taps in a row go out in order, the latest last). The same
  /// again once it is lost is its "Try again".
  Future<TapOutcome> setReady(bool ready) async {
    final server = _game.server;
    final stage = server.stage;
    if (stage == null || server.ready == null) {
      return const Declined(DeclineReason.notThisStage);
    }
    if (server.inLook && !ready) {
      return const Declined(DeclineReason.lookIsFinal);
    }
    final request = ReadyRequest(stage, ready: ready);
    if (_isLost(OutboxLane.ready, request)) return retry(OutboxLane.ready);
    if (_game.me.ready == ready) return const Declined(DeclineReason.unchanged);
    return _submit(OutboxLane.ready, stage, request);
  }

  /// 09: a tap on a row picks it (nobody else hears of it); [targetId] null
  /// is no one. Once the vote is given a pick is the screen's own until it
  /// is given, so one sent then is declined.
  Future<TapOutcome> pickVote(int? targetId) => _vote(targetId, lock: false);

  /// 09: "Vote for {name}", or "Change to {name}" once given: it counts,
  /// without waiting for any pick still on its way. The same again once it is lost is its
  /// "Try again".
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
    final stage = _game.server.stage!;
    final request = VoteRequest(stage, targetId: targetId, lock: lock);
    if (_isLost(OutboxLane.vote, request)) return retry(OutboxLane.vote);
    final given = _game.me.myVote;
    if (given != null && given.locked) {
      if (!lock) return const Declined(DeclineReason.locked);
      if (given.targetId == targetId) {
        return const Declined(DeclineReason.unchanged);
      }
    }
    return _submit(OutboxLane.vote, stage, request);
  }

  /// A tap on the name of the last player the table waits for (08, 09): the
  /// table knocks for them. One at a time; lost or too late it is over, never
  /// an error (the server holds them apart).
  Future<void> knock() async {
    final server = _game.server;
    final last = Knock.askable(server), stage = server.stage;
    if (last == null || stage == null || _knocking) return;
    final heard = _knockHeard, knock = _game.knock;
    if (heard != null && knock?.seat == last) {
      if (ref.read(phoneStopwatchProvider)() - heard < Knock.apart) {
        // Their phone has just had one: the tag answers here, nobody is
        // knocked for again.
        _update((s) => s.copyWith(knock: Knock(last, knock!.count + 1)));
        return;
      }
    }
    _knocking = true;
    try {
      final answer = await playerRequest(
        (door) => _service.knock(door, gameId, playerId: last, stage: stage),
      );
      if (answer == StageAnswer.stale && ref.mounted) unawaited(refresh());
    } finally {
      _knocking = false;
    }
  }

  bool _knocking = false;

  /// When the table last heard a knock.
  Duration? _knockHeard;

  /// My night held for the first time this game: acknowledge every night
  /// result `/me/` lists. Every phone sends it once, results or not; whether
  /// it is done is read from `/me/` (`night_results_seen`), so a restart does
  /// not send it again once the server has it.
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
  /// tap. Sent until it is answered ([TableSendings]); a table found to have
  /// moved on already is the same success.
  Future<void> playAgain() => _atTable(() async {
    final LobbyState? lobby;
    _playingAgain = true;
    try {
      lobby = await ref
          .read(tableSendingsProvider.notifier)
          .playAgain(_game.server.lobbyCode, gameId: gameId);
    } catch (e) {
      // The table moved on (its event said so) but this answer is not there
      // to seat the phone: where it sits is read.
      if (_movedWhilePlaying && ref.mounted) askWhere(ref);
      throw _refused(e, BannerCopy.cannotDeal) ?? e;
    } finally {
      _playingAgain = false;
      _movedWhilePlaying = false;
    }
    if (!ref.mounted || lobby == null) return true;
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
  /// hears it (its "Not sent."). A refusal (the table has moved on, the
  /// phone has left) says nothing: where the phone sits is read. False: the
  /// table has moved on (`wrong_stage`), so there is no mark to set any more.
  /// A tap queued behind one in flight gets true at once: only the caller
  /// whose tap is in flight hears a refusal, or no answer.
  Future<bool> setAgain(bool again) async {
    _update((s) => s.copyWith(againTap: again));
    if (_againOut) {
      _againNext = again;
      return true;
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
        if (!ref.mounted) return true;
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
      return true;
    } catch (e) {
      _againNext = null;
      if (!ref.mounted) return true;
      _update((s) => s.copyWith(clearAgainTap: true));
      if (!serverAnswered(e)) rethrow;
      askWhere(ref);
      return !(e is UnhandledHttpException && e.code == 'wrong_stage');
    } finally {
      _againOut = false;
    }
  }

  /// Leaves the table this game was played at (a table already gone: the
  /// same, with "This table has closed." on 01; a phone already off it
  /// counts as left, as at 02). Sent until it is answered
  /// ([TableSendings]).
  Future<void> leaveTable() => _atTable(() async {
    try {
      await ref
          .read(tableSendingsProvider.notifier)
          .leave(_game.server.lobbyCode, gameId: gameId);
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
  Future<void> _atTable(Future<bool> Function() call) async {
    try {
      final seated = await call();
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
    _dropTaps();
    if (state.value case final game? when _named) {
      ref.read(tableSendingsProvider.notifier).tableGone(game.server.lobbyCode);
    }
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
