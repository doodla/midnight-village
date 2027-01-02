import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/healing/healing.dart';
import '../../../core/host/host_change.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/perf/perf.dart' show Perf, VoteRoute;
import '../../../core/requests/player_request.dart';
import '../../../design_system/copy/copy.dart';
import '../../../design_system/primitives/pending.dart' show RequestRefused;
import '../../../design_system/primitives/countdown.dart' show Countdown;
import '../../../core/websocket/reopen_on_network_return.dart';
import '../../../core/websocket/socket_health.dart';
import '../../../core/websocket/websocket_channel.dart';
import '../../../design_system/night/night_pick.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_notifier.dart';
import '../../lobby/domain/lobby_state.dart';
import '../../lobby/domain/where_am_i.dart';
import '../../lobby/presentation/join_flow.dart';
import '../../lobby/presentation/lobby_notifier.dart';
import '../../lobby/presentation/table_sendings.dart';
import '../../lobby/presentation/where_am_i_provider.dart';
import '../data/game_service.dart';
import '../domain/game_event.dart';
import '../domain/game_me.dart';
import '../domain/game_outcome.dart';
import '../domain/server_clock.dart';
import '../domain/stage_progress.dart';
import 'game_socket.dart';
import 'outbox.dart';
import 'socket_actions.dart';
import 'tap_sending.dart';

export 'outbox.dart';

part 'live_game.g.dart';
part 'live_game_state.dart';
part 'live_game_events.dart';
part 'live_game_sending.dart';
part 'live_game_taps.dart';

/// A game for the shell's screens, keyed by game id. The game id comes from
/// `/me/table/` (`tableScreenProvider`), so a new deal replaces this game.
///
/// Server state in: `/me/` fetches go out one at a time (a request made
/// while one is out runs once after it), so a reply can never overtake a
/// newer one. A failed fetch is made again with backoff until one succeeds;
/// socket events only ask for a fetch or update a value `/me/` holds in the
/// same form ([GameEvent]); reconnect, resume and the stage's deadline fetch
/// too. The screen is a function of fetched state alone.
///
/// Taps out: through the [Outbox], one tap per kind on its way, later taps
/// coalescing to the latest, each keyed to its stage (and turn) and dropped
/// when that ends. One without an answer is sent again until the server has
/// it ([TapSending]). The shown state is derived from it.
///
/// A copy that reaches the server late cannot undo a newer tap: a choose says
/// how many came before it, a ready and a vote when they were tapped
/// (contract, section 9).
///
/// Riverpod's own retry is off ([noRetry]): this notifier retries its
/// fetches itself, and a Riverpod rebuild would drop the taps in flight.
@Riverpod(retry: noRetry)
class LiveGameNotifier extends _$LiveGameNotifier
    with _LiveGameSending, _LiveGameTaps, _LiveGameEvents {
  StreamSubscription<dynamic>? _events;
  @override
  Timer? _healTimer;
  @override
  Timer? _retryTimer;
  int _failedFetches = 0;
  @override
  Timer? _outcomeTimer;
  int _failedOutcomes = 0;

  /// Down, or not up yet: the next "connected" reads everything again
  /// (a socket that opens hears nothing said before it listened).
  @override
  bool _wasDisconnected = true;

  bool _building = false;

  /// The first read, while [build] waits for it: a view of this phone's own
  /// may come before it ([_loadedByView]).
  Future<FetchedMe>? _firstRead;
  Completer<FetchedMe?>? _viewCame;
  @override
  Future<void>? _loop;
  bool _again = false;

  /// `/me/` fetches sent: a confirming tap waits for one sent after its
  /// answer.
  @override
  int _sentFetches = 0;

  /// The server's clock: every stage clock counts with it ([untilServer]).
  // A clock still on screen after the provider is gone (a leaving crossfade)
  // reads the phone's clock, not a dead ref.
  @override
  late final _serverClock = ServerClock(
    () => ref.mounted ? ref.read(clockProvider)() : DateTime.now(),
    () => _stopwatch(),
  );
  late final _stopwatch = ref.read(phoneStopwatchProvider);

  /// The stage and deadline whose deadline has passed (polling).
  String? _passedKey;

  /// Asked once per mismatch: the table behind `/me/`, `/me/` behind it.
  @override
  String? _tableAskedAt;
  @override
  String? _meAskedAt;

  /// The results count this phone has acknowledged in this session.
  @override
  int? _acked;

  @override
  GameService get _service => ref.read(gameServiceProvider);
  @override
  HealTiming get _timing => ref.read(healTimingProvider);

  @override
  Future<LiveGame> build(String gameId) async {
    final health = ref.read(socketHealthProvider);
    ref.onDispose(() {
      health.report(SocketHealth.game(gameId), up: false);
      _events?.cancel();
      _slowReconnect?.cancel();
      _healTimer?.cancel();
      _retryTimer?.cancel();
      _outcomeTimer?.cancel();
      _stopSending();
      _actions.disconnect();
    });
    ref.watch(gamePlaceProvider(gameId)).says = () =>
        (ref.mounted ? state.value?.placeName : null) ?? GamePlace.none;
    // Listen first, so nothing said while the first fetch is out is missed.
    _events = ref
        .watch(gameWebSocketStreamProvider(gameId))
        ?.listen(
          _onMessage,
          onError: (Object e) => logger.w('LiveGame: socket', error: e),
        );
    ref.listen(
      gameConnectionStateProvider(gameId),
      (_, next) => _onConnection(next.value),
    );
    final returns = ref
        .watch(networkReturnsProvider)
        .listen((_) => _lineIsBack(sure: true));
    ref.onDispose(() => unawaited(returns.cancel()));
    ref.listen(appResumesProvider, (_, next) {
      if (!next.hasValue) return;
      _serverClock.cameBack();
      // A socket that missed its beat while the phone was away is opened
      // again at once, and its "connected" reads everything; else everything
      // is read now. One read of each kind either way.
      if (ref.read(gameWebSocketProvider(gameId))?.verify() ?? false) {
        _reopenedOnResume = true;
        return;
      }
      _healEverything();
      _lineIsBack();
      _actions.checkAgain();
    });
    ref.listen(myTableProvider, (_, next) => _compareTable(next.value));
    // A request is signed as whoever is signed in when it leaves: a tap of the
    // player before is not sent as the next.
    ref.listen(authProvider.select(_playerOf), (_, _) => _dropTaps());

    _building = true;
    _sentFetches++;
    final viewCame = _viewCame = Completer<FetchedMe?>();
    final read = _firstRead = _service.fetchMeTimed(gameId);
    try {
      final fetched = await Future.any([read, viewCame.future]);
      if (viewCame.isCompleted) return state.requireValue;
      fetched!;
      _clockFrom(fetched);
      _failedFetches = 0;
      _afterApply(fetched.me);
      return LiveGame._(server: fetched.me, outbox: Outbox.empty);
    } catch (e) {
      if (viewCame.isCompleted) return state.requireValue;
      // A game `/me/table/` does not name that answers "gone" is let go
      // quietly (a read ahead of the table's); anything else is read again.
      if (e is! NotFoundException || _named) _scheduleRetry();
      // Refused: not a player of this game (a seat that was wrong).
      if (e is ForbiddenException) _invalidateTable();
      rethrow;
    } finally {
      if (!viewCame.isCompleted) {
        _building = false;
        if (_again) {
          // After the state is set (the event loop's next turn), not before.
          _again = false;
          Timer.run(() => unawaited(refresh()));
        }
      }
    }
  }

  /// This phone's own view came before the first read did: it is the first
  /// load (its state is set), and [build] waits no longer. The read is then
  /// one like any other, still out: what it brings is weighed when it lands
  /// ([_accept]), and what was asked for meanwhile goes after it.
  @override
  void _loadedByView() {
    if (!_building) return;
    _building = false;
    _viewCame!.complete(null);
    _loop = _runLoop(out: _firstRead).whenComplete(() => _loop = null);
  }

  // ---------------------------------------------------------------------------
  // Server state in
  // ---------------------------------------------------------------------------

  /// Fetches `/me/` now, or once more after the fetch that is out. Works
  /// before the first load succeeded too (it then is the first load).
  @override
  Future<void> refresh() {
    if (!ref.mounted) return Future.value();
    if (_building) {
      _again = true;
      return Future.value();
    }
    final running = _loop;
    if (running != null) {
      _again = true;
      return running;
    }
    return _loop = _runLoop().whenComplete(() => _loop = null);
  }

  /// [out]: a read already on its way, waited for first.
  Future<void> _runLoop({Future<FetchedMe>? out}) async {
    if (out != null) {
      await _land(_sentFetches, out, answered: () => true);
      if (!_again || !ref.mounted) return;
    }
    do {
      _again = false;
      final views = _viewsTold;
      await _land(
        ++_sentFetches,
        _service.fetchMeTimed(gameId),
        answered: () => _viewsTold != views,
      );
    } while (_again && ref.mounted);
  }

  /// Read number [seq] as it lands. [answered]: a view of a later stage came
  /// while it was out, so its failing is no failure and nothing is tried
  /// again for it, but for the clock ([_readForClock]) or a stage later still
  /// that a beat told ([_behindBeat]).
  Future<void> _land(
    int seq,
    Future<FetchedMe> read, {
    required bool Function() answered,
  }) async {
    try {
      final fetched = await read;
      if (!ref.mounted) return;
      _accept(seq, fetched, crossed: answered());
      if (_behindBeat) {
        _beatAskedAt = _beatAhead;
        _again = true;
      }
      _lineHeard(read: seq);
    } on NotFoundException {
      if (ref.mounted) _tableGone();
    } catch (e, stack) {
      if (!ref.mounted) return;
      logger.w('LiveGame: fetch failed', error: e);
      if (e is ForbiddenException) _invalidateTable();
      if (answered() && !_behindBeat) return _readForClock();
      final current = state.value;
      if (current == null) {
        // Failing once is news; failing again is not (no frame for it).
        if (!state.hasError) state = AsyncError(e, stack);
      } else {
        _update((s) => s.copyWith(fetchFailing: true));
        _armHealing(current.server);
      }
      // Whatever asked for this fetch (a taken choose, an event, a "Try
      // again") still needs it: again, with backoff, until one succeeds.
      _scheduleRetry();
    } finally {
      if (ref.mounted && _behindTable) _again = true;
      _beatAhead = _tableAhead = null;
    }
  }

  /// Applies the `/me/` of fetch number [seq], unless this phone was told a
  /// newer stage meanwhile (its own view on the socket, [_acceptView]): the
  /// newest wins ([GameMe.place]), so a read that crossed it changes nothing.
  /// One of the same stage that [crossed] a view may be the older of the two:
  /// it changes nothing either when a read made after it follows (`_again`).
  void _accept(int seq, FetchedMe fetched, {required bool crossed}) {
    final current = state.value;
    final me = fetched.me;
    _clockFrom(fetched);
    _failedFetches = 0;
    _retryTimer?.cancel();
    if (current != null &&
        (me.place < current.server.place ||
            crossed &&
                (_again || _behindTable) &&
                me.place == current.server.place)) {
      if (current.fetchFailing) _update((s) => s.copyWith(fetchFailing: false));
      return;
    }
    _heldProgress = null;
    _viewTaken(me, current);
    final outbox = _afterRead(
      (current?.outbox ?? Outbox.empty).afterFetch(me, seq),
      me,
    );
    _set(
      current == null
          ? LiveGame._(server: me, outbox: outbox)
          : current.copyWith(
              server: me,
              outbox: outbox,
              tableClosed: false,
              fetchFailing: false,
            ),
    );
    _afterApply(me);
    // A queued tap whose lane was waiting on a dropped request goes now.
    for (final lane in OutboxLane.values) {
      _next(lane);
    }
  }

  @override
  void _afterApply(GameMe me, {bool told = false}) {
    if (_actions.available) {
      ref.read(gameWebSocketProvider(gameId))?.probeWhenQuiet =
          me.phase == GamePhase.voting;
    }
    _armHealing(me);
    _service.askAhead(me);
    final table = ref.read(myTableProvider.exists)
        ? ref.read(myTableProvider).value
        : null;
    _compareTable(table, me: me);
    // A view of the end is followed by the table's game_results, which
    // carries the results ([_results]); a read of the end loads them.
    if (me.phase == GamePhase.results && !told) {
      if (state.value?.outcome == null) {
        _outcomeTimer?.cancel();
        _outcomeTimer = null;
      }
      _loadOutcomeSoon();
    }
  }

  /// The results are read now, unless they are held or on their way.
  @override
  void _loadOutcomeSoon() {
    if (state.value?.outcome != null || _outcomeOut) return;
    _outcomeTimer ??= Timer(Duration.zero, _loadOutcome);
  }

  /// The results held are read again at the end board (their marks may have
  /// moved unheard); a phone not at the results has no marks to heal.
  @override
  void _reloadOutcome() {
    final held = state.value;
    if (held?.outcome == null || _outcomeOut) return;
    if (held!.server.phase != GamePhase.results) return;
    _outcomeTimer ??= Timer(Duration.zero, _loadOutcome);
  }

  /// A read of the results is out (a beat asking again waits for it).
  bool _outcomeOut = false;

  /// A view answered what a failed read was tried again for: the retry and
  /// its count stop.
  @override
  void _clearFetchFailure() {
    _retryTimer?.cancel();
    _failedFetches = 0;
  }

  /// The results, fetched until they load (or the game is no longer at the
  /// results), with backoff.
  Future<void> _loadOutcome() async {
    _outcomeTimer = null;
    if (!ref.mounted) return;
    _outcomeOut = true;
    final held = state.value?.outcome;
    try {
      final outcome = await _service.fetchOutcome(gameId);
      _outcomeOut = false;
      _failedOutcomes = 0;
      // The line brought them meanwhile, and marks since that this read may
      // not hold.
      if (!ref.mounted || held == null && state.value?.outcome != null) return;
      _update((s) => s.copyWith(outcome: outcome, outcomeFailing: false));
    } catch (e) {
      _outcomeOut = false;
      logger.w('LiveGame: results not fetched', error: e);
      if (!ref.mounted) return;
      final atResults = state.value?.server.phase == GamePhase.results;
      if (atResults && state.value?.outcome == null) {
        _update((s) => s.copyWith(outcomeFailing: true));
        _outcomeTimer = Timer(
          _timing.retryAfter(_failedOutcomes++),
          _loadOutcome,
        );
      }
    }
  }

  void _clockFrom(FetchedMe fetched) {
    final dated = _serverClock.heard(
      fetched.serverTime,
      stamp: true,
      by: Countdown.movedBy,
    );
    if (_clockFromView(fetched.me) || dated) _tellClocks();
  }

  /// A view says when its stage opened, not what time it is: a timed stage
  /// shows no number until a `/me/` answers ([untilServer]), so it is read
  /// until one does.
  @override
  void _readForClock() {
    if (_serverClock.answered || _loop != null && _again) return;
    if (state.value?.server.deadline != null) _scheduleRetry();
  }

  /// A view's stage had opened before the view was built: a floor for the
  /// server's clock, true to the moment on a view pushed as it opens.
  @override
  bool _clockFromView(GameMe me) =>
      _serverClock.heard(me.stageStartedAt, by: Countdown.movedBy);

  /// Tells the clocks on screen that the server's clock was first read, or
  /// moved: they read again now, not at their next tick.
  final clockMoved = ValueNotifier<int>(0);

  /// The read after the deadline is timed by the same clock, so it is timed
  /// again too: the answer that moved the clock may change nothing else.
  @override
  void _tellClocks() {
    clockMoved.value++;
    if (state.value case final held?) _armHealing(held.server);
  }

  /// How long until [time] on the server's clock ([ServerClock]: the highest
  /// floor any answer or view gave it, never moved back by one that knows
  /// less).
  @override
  Duration _untilServer(DateTime time) => _serverClock.until(time);

  /// How long until [time] on the server's clock, as the stage's countdown
  /// reads it (the same clock the deadline fetch is timed by); null until a
  /// `/me/` of this game has answered: not known, so no number is drawn.
  Duration? untilServer(DateTime time) =>
      _serverClock.answered ? _untilServer(time) : null;

  /// One fetch after the stage's deadline; while a fetch past it still
  /// shows the same stage, one every [HealTiming.poll] until it changes. A
  /// stage with no deadline heals on reconnect and resume.
  void _armHealing(GameMe me) {
    _healTimer?.cancel();
    final deadline = me.deadline;
    if (deadline == null) return;
    final key = '${me.stage}@$deadline';
    if (key == _passedKey) {
      _healTimer = Timer(_timing.poll, refresh);
      return;
    }
    final wait = _untilServer(deadline) + _timing.afterDeadline;
    _healTimer = Timer(wait.isNegative ? Duration.zero : wait, () {
      _passedKey = key;
      unawaited(refresh());
    });
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    _retryTimer = Timer(
      _timing.retryAfter(_failedFetches++),
      () => unawaited(refresh()),
    );
  }

  /// Asks for `/me/table/` again, only for a game it names ([_named]).
  @override
  void _invalidateTable() {
    if (_named) askWhere(ref);
  }

  /// Whether `/me/table/` names this game. Until it does (a game read beside
  /// the table's as the app opens, or from a deal's answer), this notifier
  /// only reads: it closes nothing, says nothing and never asks for the
  /// table again; only what `/me/table/` names can.
  @override
  bool get _named {
    if (!ref.read(myTableProvider.exists)) return false;
    final table = ref.read(myTableProvider).value;
    return table != null &&
        table.gameId == gameId &&
        table.status != TableStatus.waiting;
  }

  @override
  void _update(LiveGame Function(LiveGame) change) {
    if (!ref.mounted) return;
    final current = state.value;
    if (current != null) _set(change(current));
  }

  /// The one way a loaded game's state is set: only when it differs
  /// ([LiveGame.==]). The same `/me/` again (the poll past a deadline, a
  /// heal, a reconnect), a retry that fails again, a presence already known:
  /// nothing is told, so nothing is drawn.
  @override
  void _set(LiveGame next) {
    if (state case AsyncData(:final value) when value == next) return;
    state = AsyncData(next);
  }

  @override
  LiveGame get _game => state.requireValue;

  @override
  void _setOutbox(Outbox outbox) => _update((s) => s.copyWith(outbox: outbox));

  /// The quiet host line has been shown.
  void clearHostNotice() => _update((s) => s.copyWith(clearHostNotice: true));
}

/// The player this phone is signed in as.
int? _playerOf(AuthState auth) => switch (auth) {
  AuthAuthenticated(:final user) => user.id,
  _ => null,
};
