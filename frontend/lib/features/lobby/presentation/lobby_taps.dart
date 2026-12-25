part of 'lobby_notifier.dart';

/// What the host's phone sends from the lobby: the half of [LobbyNotifier]
/// that goes out (the setting taps on the settings lane, "Try again", the
/// deal, leaving). The other half, in lobby_notifier.dart, is what comes in:
/// the reads, the socket, the host moving. One class in two files, so each
/// can be read whole.
mixin _LobbyTaps on _$LobbyNotifier, _LobbyOffTable {
  // What this half uses of the other, defined in [LobbyNotifier].
  abstract LobbyState? _base;
  void _putBase(LobbyState base);
  void _showServer(LobbyState fresh);
  LobbyState _adopt(LobbyState fresh);
  Future<T> _hostAction<T>(Future<T> Function() call);
  void _applyStartedGame(String id, {required bool heard});
  Future<void> refreshLobby();

  /// The settings lane's requests, one after another: each change's send
  /// runs when the one before it is done.
  Future<void> _settingsQueue = Future.value();

  /// The host picks a deck chip: the server builds that deck at the deal.
  Future<void> chooseChip(DeckChip chip) =>
      _changeSettings(LobbyService.deckChip(chip));

  /// The host's own card list (the server's `deal` says whether it fits).
  Future<void> useCustomDeck(Map<String, int> roles) =>
      _changeSettings(LobbyService.customDeck(roles));

  /// The host sets how many players the game is for (3 to 10), or opens the
  /// table to whoever comes (null; offered only with an automatic deck, so a
  /// deck of the host's own is never quietly dropped).
  Future<void> setSeats(int? seats) => _changeSettings({'seats': seats});

  /// The host starts a custom deck from [roles] (the deck shown), for
  /// [seats] players when the table is open (a custom deck is built for a
  /// number).
  Future<void> startCustomDeck(Map<String, int> roles, {int? seats}) =>
      _changeSettings({...LobbyService.customDeck(roles), 'seats': ?seats});

  /// One tap on the grid: the custom deck as it now stands, stored at once
  /// (the server's `deal` says whether it fits).
  Future<void> setRoles(Map<String, int> roles) =>
      _changeSettings({'roles': roles});

  /// When the last offer was tapped: always rising, also if the phone's clock
  /// is put back.
  int _offerAsked = 0;

  /// The host's one tap on the cards the server offers: [offer] as it was
  /// shown at the tap, never the newest.
  Future<void> useOffer(CardOffer offer) {
    final asked = _offerAsked = math.max(
      ref.read(clockProvider)().millisecondsSinceEpoch,
      _offerAsked + 1,
    );
    final lobby = state.value;
    final (key, deck) = lobby != null && lobby.table.autoDeck
        ? ('deck_cards', lobby.deckCards)
        : ('roles', lobby?.roleConfig ?? const <String, int>{});
    return _change(
      (n) => OfferChange(
        offer,
        {key: offer.appliedTo(deck), 'seats': ?offer.seats},
        n,
        asked: asked,
      ),
    );
  }

  /// One length on the set-up page (a settings key, in seconds).
  Future<void> setLength(String key, int seconds) =>
      _changeSettings({key: seconds});

  /// The host's hold on 03's word "Players", the hidden switch: practice
  /// players on for this table; once on, with none seated, off again (the row
  /// goes). With some seated a hold does nothing: they are taken away one by
  /// one with the minus, so a thumb resting on the word never removes
  /// everyone.
  Future<void> togglePractice() {
    final lobby = state.value;
    if (lobby == null) return Future.value();
    if (!lobby.practiceOn) {
      return _change((n) => PracticeChange(const PracticeAsk(on: true), n));
    }
    if (lobby.practiceCount > 0) return Future.value();
    return _change((n) => PracticeChange(const PracticeAsk(on: false), n));
  }

  /// How many practice players sit at the table (03's Practice stepper).
  Future<void> setPracticeCount(int count) =>
      _change((n) => PracticeChange(PracticeAsk(count: count), n));

  /// Sends [patch] on the settings lane ([_change]).
  Future<void> _changeSettings(Map<String, Object?> patch) =>
      _change((n) => SettingsChange(patch, n));

  /// Shows a change at once (over the server's lobby, with every change
  /// before it) and sends it after them, one at a time, in the order tapped.
  /// The answer is the server's lobby; a refusal drops it and reads the lobby
  /// again (nothing to send again); no answer says "Not sent." with "Try
  /// again" ([_resendUnsent]). [make] takes the change's number.
  Future<void> _change(LaneChange Function(int number) make) {
    if (_base == null) return Future.value();
    // The deal was tapped for the table as it was.
    ref.read(tableSendingsProvider.notifier).stop(TableTap.start);
    final (lane, _) = _lane.ask(make);
    _lane = lane;
    // Queued before it is shown: whatever showing sets off, the send is
    // already in line.
    final sent = _settingsQueue = _settingsQueue.then((_) => _sendGuarded());
    _showLane();
    return sent;
  }

  /// Shows the lane over the lobby under the screen (after a transition that
  /// brings no lobby of the server's).
  void _showLane() {
    final base = _base;
    if (base != null) state = AsyncData(_lane.over(base));
  }

  /// The deal's refusal words go (a new deal, or "Try again").
  void _clearDealRefused() {
    final base = _base;
    if (base?.dealRefused != null) {
      _putBase(base!.copyWith(dealRefused: null));
    }
  }

  /// [_send], and nothing it throws can stop the lane: the change it had out
  /// counts as not sent ("Not sent.", "Try again"), the queue goes on, and a
  /// deal behind it is never left busy.
  Future<void> _sendGuarded() async {
    try {
      await _send();
    } catch (e, stack) {
      logger.e('A settings send failed', error: e, stackTrace: stack);
      if (!ref.mounted) return;
      if (_lane.out != null) _lane = _lane.lose();
      _showLane();
    }
  }

  /// Sends the lane's next change: its turn has come (the one before it is
  /// done, and after a refusal or a loss the lobby read too).
  Future<void> _send() async {
    // The table was left while this waited its turn: nothing to send.
    if (!ref.mounted) return;
    final (lane, change) = _lane.sendNext();
    // One send is queued per change asked, and they run one at a time;
    // nothing to send: a 403 dropped what waited (the host role moved).
    if (change == null) return;
    _lane = lane;
    final service = ref.read(lobbyServiceProvider);
    try {
      final answer = await _hostAction(
        () => playerRequest(
          (door) => switch (change) {
            SettingsChange(:final patch) => service.patchSettings(
              door,
              code,
              patch,
            ),
            PracticeChange(:final ask) => service.setPractice(
              door,
              code,
              on: ask.on,
              count: ask.count,
            ),
            OfferChange(:final offer, :final asked) => service.useOffer(
              door,
              code,
              offer,
              asked: asked,
            ),
          },
        ),
      );
      if (!ref.mounted) return;
      _lane = _lane.taken();
      // The answer is the server's lobby with this change (unless a newer
      // one is shown already); what is still on its way goes over it.
      _showServer(_adopt(answer));
    } on NoLongerHostException {
      // The role moved: the lobby was read again and this phone is a guest
      // now, which its screen shows with no words: nothing waits to be sent
      // or dealt, no "Not sent.".
      _lane = _lane.forbidden();
      if (!ref.mounted) return;
      _showLane();
      await refreshLobby();
    } catch (e) {
      if (!ref.mounted) return;
      if (serverAnswered(e)) {
        // An answer, not a loss: the server refused this change (the table
        // moved under it: someone joined, another length changed first, the
        // seats filled). It is dropped and the lobby read again; a deal
        // behind it does not go.
        _lane = _lane.refused();
        logger.d('Change refused ($e)');
        _showLane();
        await refreshLobby();
        return;
      }
      logger.d('Change not sent ($e)');
      _lane = _lane.lose();
      _showLane();
      await refreshLobby();
    }
  }

  /// Every change not sent, again: each with only the keys no newer change
  /// has asked for since ([SettingsLane.takeResend]), so a newer value on
  /// the same key, answered or on its way, is never undone; a change with
  /// nothing left is not sent.
  Future<void> _resendUnsent() async {
    final (lane, again) = _lane.takeResend();
    _lane = lane;
    Future<void> last = Future.value();
    for (final make in again) {
      last = _change(make);
    }
    await last;
  }

  /// "Try again" after "Not sent.": every change not sent, oldest first, then
  /// the deal if it did not go ([deal] sends the changes first itself). With
  /// a refused value still on screen it reads the lobby (a read is what
  /// takes the value off) and the deal stays back: the next "Try again"
  /// deals what the read shows.
  Future<void> retry() async {
    _clearDealRefused();
    if (_lane.refusedShown) {
      unawaited(_resendUnsent());
      await refreshLobby();
      return;
    }
    if (_lane.dealHeld) {
      await deal();
      return;
    }
    await _resendUnsent();
  }

  /// "Try again" on the set-up page (03), whose "Not sent." is only for the
  /// changes: every change not sent, again, never the deal (a deal that did
  /// not go is the table's line and the table's "Try again"). A refused
  /// value still on screen: the lobby is read too.
  Future<void> retryChanges() async {
    final resent = _resendUnsent();
    if (_lane.refusedShown) await refreshLobby();
    await resent;
  }

  /// The one deal under way (waiting behind the lane, or out): a deal or a
  /// "Try again" meanwhile joins it.
  Future<String?>? _dealing;

  /// When the host last tapped it: it may wait behind the lane since.
  DateTime? _dealTapped;

  /// Deals (host only): the game id, or null when the deal did not happen.
  /// What is dealt is what the screen shows at the tap: every lost change
  /// (on screen, with "Not sent.") goes again first, the deal behind them;
  /// one of them lost or refused keeps it back, and so do a refused value
  /// still on screen and a tap while it waits: "Not sent." with "Try
  /// again", never silence. No answer: the same. A refusal: why, in the
  /// player's words ([LobbyNotifier.dealRefusal]), never a bare "Not
  /// sent.". A host role that moved meanwhile says nothing: the screen is a
  /// guest's now.
  Future<String?> deal() {
    _clearDealRefused();
    _dealTapped = ref.read(clockProvider)();
    final running = _dealing;
    // One deal at a time: while it waits or is out, a second deal is it.
    if (running != null && !_lane.notSent) return running;
    if (_lane.refusedShown) {
      _lane = _lane.dealLost();
      _showLane();
      return running ?? Future.value();
    }
    unawaited(_resendUnsent());
    _lane = _lane.dealBehind();
    _showLane();
    // A "Try again" after a loss while the deal still waits re-arms it.
    return running ??
        (_dealing = _dealAfterLane().whenComplete(() => _dealing = null));
  }

  Future<String?> _dealAfterLane() async {
    // Every change before it answered (a "Try again" meanwhile asks more,
    // and the deal waits for those too).
    while (_lane.dealWaiting && _lane.pending.isNotEmpty) {
      await _settingsQueue;
      if (!ref.mounted) return null;
    }
    final (lane, go) = _lane.dealGoes();
    _lane = lane;
    if (!go) {
      _showLane();
      return null;
    }
    final dealt = startGame(tapped: _dealTapped);
    // A change tapped while the deal is out goes after its answer.
    _settingsQueue = _settingsQueue.then(
      (_) => dealt.then<void>((_) {}, onError: (Object _) {}),
    );
    try {
      final id = await dealt;
      _lane = _lane.dealTaken();
      // The deal worked. 02's Deal stays busy (the caller's busy lasts as
      // long as this call) until `/me/table/` names the next screen, so the
      // button is never live again in the gap between the answer and the
      // nightfall. (`startGame` has made the table's game known, which has the
      // table read again; a phone that listens to no table, or a read that
      // is not wanted, waits for nothing.)
      // A read that is failing frees the button all the same (the screen
      // puts its lantern out over the table while it is).
      if (ref.mounted && ref.read(myTableProvider.exists)) {
        await readAnswered(ref, myTableProvider);
      }
      return id;
    } on NoLongerHostException {
      _lane = _lane.settle();
      _showLane();
      return null;
    } catch (e) {
      if (!ref.mounted) return null;
      final refusal = LobbyNotifier.dealRefusal(e);
      _lane = refusal.answered ? _lane.dealRefused() : _lane.dealLost();
      final base = _base;
      if (base != null) _putBase(base.copyWith(dealRefused: refusal.why));
      // The table's new verdict sets the button (the screen keeps it busy
      // until it is read).
      if (refusal.answered) await refreshLobby();
      return null;
    }
  }

  /// Starts the game (host only): its id, or null when this phone is at no
  /// table any more. Sent until it is answered ([TableSendings]), but only as
  /// the table was at the tap: a copy sent by itself reads the lobby first,
  /// and deals nothing when a player, the host or a setting is another now
  /// ("Not sent.", over the table as it is). [tapped]: when, if it waited.
  Future<String?> startGame({DateTime? tapped}) async {
    final asked = _base;
    final service = ref.read(lobbyServiceProvider);
    try {
      final id = await _hostAction(
        () => ref.read(tableSendingsProvider.notifier).send<String>(
          TableTap.start,
          code,
          (copy) async {
            if (copy.repeat) {
              final now = await service.fetchLobby(code);
              if (now.status != asked?.status) return _gameOn(service);
              if (asked == null || !sameDeal(asked, now)) {
                if (ref.mounted) _showServer(_adopt(now));
                throw const TableChanged();
              }
            }
            try {
              return await service.startGame(copy.door, code);
            } catch (e) {
              // Refused because a copy before it dealt: no code says so, so
              // the table is read.
              if (copy.alone || !serverAnswered(e)) rethrow;
              return await _gameOn(service) ?? (throw e);
            }
          },
          tapped: tapped,
        ),
      );
      // The host does not have to wait for the lobby event to open the game.
      if (!ref.mounted) return id;
      id == null ? askWhere(ref) : _applyStartedGame(id, heard: true);
      return id;
    } catch (e, stack) {
      logger.e('Error starting game', error: e, stackTrace: stack);
      rethrow;
    }
  }

  /// The game this phone is in at this table, by `/me/table/`; null: none.
  Future<String?> _gameOn(LobbyService service) async {
    final where = await service.fetchMyTable();
    return where?.lobbyCode == code && where?.status != TableStatus.waiting
        ? where?.gameId
        : null;
  }

  /// Leaves the table: sent until it is answered ([TableSendings]). Done when
  /// the server says so, and also when it says this phone is not at the table
  /// (an earlier copy reached it) or that the table is gone (the last one out
  /// closed it). With no answer, where the server says this phone sits
  /// decides: off this table is done. Throws [LeaveRefused] with the words to
  /// show for a refusal (the table started playing), and the error only when
  /// it is lost ("Not sent.").
  Future<void> leave() async {
    final toldOff = _toldOff;
    if (await _askToLeave() && ref.mounted) _noteLeft(toldOff: toldOff);
  }

  /// Whether this phone is off the table (else a game was dealt first).
  Future<bool> _askToLeave() async {
    try {
      return await ref.read(tableSendingsProvider.notifier).leave(code);
    } catch (e) {
      if (e is NotFoundException ||
          (e is ValidationException && e.code == _notAMember)) {
        return true;
      }
      if (!serverAnswered(e)) rethrow;
      logger.w('Leave refused: $e');
      throw LeaveRefused(
        e is UnhandledHttpException && e.statusCode == 409
            ? BannerCopy.lobbyClosed
            : BannerCopy.cannotLeave,
      );
    }
  }

  /// The server's code for a leave from a table this player is not at.
  static const _notAMember = 'not_in_lobby';

  /// This player's own name, changed ([RenameSending] sends it): the table's
  /// answer is shown, and the name is this phone's from now on ([OwnName]),
  /// wherever the player has gone meanwhile. Throws the server's refusal, the
  /// lobby read again as after any refused change, or the loss.
  Future<void> rename(Door door, String name) async {
    final ownName = ref.read(ownNameProvider);
    final LobbyState answer;
    try {
      answer = await ref.read(lobbyServiceProvider).rename(door, code, name);
    } catch (e) {
      if (serverAnswered(e) && ref.mounted) unawaited(refreshLobby());
      rethrow;
    }
    ref.mounted ? _showServer(_adopt(answer)) : ownName.late(answer);
  }
}
