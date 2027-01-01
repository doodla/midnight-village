import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/requests/player_request.dart';
import '../../../../design_system/primitives/pending.dart';
import '../../../../design_system/teach/learned_store.dart';
import '../../../lobby/presentation/lobby_notifier.dart' show lobbyProvider;
import '../../../lobby/presentation/table_sendings.dart';
import '../../../lobby/presentation/where_am_i_provider.dart';
import '../end/end_board_view.dart';
import '../live_game.dart';
import '../table_screen.dart';
import 'waits.dart' show EndWaiting;

/// Which games' end boards this device has shown in this run, and which it
/// saw being played: the reveal plays once per game result per device
/// session, and only for a phone that was in the game when the results came
/// (the phase change to `results`). Nothing is kept on the device: a phone
/// that opens or restarts in the results gets the settled board.
class EndRevealLatch {
  final _played = <String>{};
  final _shown = <String>{};

  /// This phone is at [gameId]'s night, talk or vote.
  void inPlay(String gameId) => _played.add(gameId);

  /// Whether [gameId]'s end board plays its reveal: the first time it is
  /// shown in this run, to a phone that saw the game played. Asked once per
  /// board; every later board of the same game is settled.
  bool take(String gameId) => _shown.add(gameId) && _played.contains(gameId);
}

/// The one [EndRevealLatch] of this run.
final endRevealLatchProvider = Provider<EndRevealLatch>(
  (ref) => EndRevealLatch(),
);

/// The end board (`docs/specs/frontend/end-board.md`), wired to the game: the
/// results body ([LiveGame.outcome], fetched again until it loads) drawn by
/// [EndBoardView] for this phone ([GameMe.playerId]) and its place at the
/// table (host or not, from `/me/`).
///
/// - The reveal plays once per result on this device, and only when the
///   results came while this phone was in the game ([EndRevealLatch]).
/// - Every phone: "Leave" (to 01) and "Play again". The host's takes the
///   table back to waiting at once, whoever is marked (every phone then goes
///   to 02, by `/me/table/`); a guest's sets or clears their mark, shown on
///   the tap ([LiveGameNotifier.setAgain]), with who starts the next game
///   while the host is at the table. The marks and the cards of those who
///   left are the results' ([LiveGame.marksFor]).
/// - A request is a [Pending]: the tapped control is busy until the screen it
///   leads to is up; one that fails says so on one line, with "Try again"
///   when no answer came. A mark that got no answer says so on the same
///   line; its "Try again" sends the mark as it was tapped.
/// - A guest's board holds the table's lobby (its read and its socket): play
///   again lands on 02 drawn from it, with no read after the event, and a
///   deal straight after it lands on 04 from the lobby's `game_started`
///   (the host's own answer seats the host with its lobby).
/// - "What happened"'s first-time cue is the learned cue [Cue.endStep].
/// - Play again while What happened is open: the phone stays in it
///   ([LocalSteps.finishingStory]) and its banner says a new game has
///   started; at its end, stepped back from, or on a tap on "Play again",
///   the phone goes to 02. That tap sends no mark (there is none to set any
///   more); it only reads where the phone sits. A guest whose last tap there
///   was "Play again" does not stay: they go to 02 with the host. One who
///   took it back, or tapped Leave since, stays, also when that request was
///   lost. A deal first takes the phone into the new game, as on any board.
/// - Until the results arrive: the board's own picture over it and the
///   wait hung below it, its lantern out while their fetch is failing
///   ([EndWaiting]); the board stands up there when they come.
class EndScreen extends ConsumerStatefulWidget {
  const EndScreen({super.key, required this.gameId, required this.game});

  final String gameId;

  /// The game as the shell has it; null while its first `/me/` loads.
  final LiveGame? game;

  @override
  ConsumerState<EndScreen> createState() => _EndScreenState();
}

class _EndScreenState extends ConsumerState<EndScreen> {
  final _pending = Pending();
  EndAct? _act;

  /// The guest's last mark got no answer: the mark it asked for.
  bool? _markLost;

  /// The guest's last tap on "Play again": the mark it asked for, and the
  /// steps as they were. What happened opened since then is the later wish,
  /// and that tap does not close it.
  ({bool on, StepRecord steps})? _asked;

  /// Whether this board plays its reveal: asked of the latch once, the first
  /// time the results are here.
  bool? _reveal;

  /// What sends Play again and Leave: it outlives this screen.
  late final TableSendings _sendings;

  @override
  void initState() {
    super.initState();
    _sendings = ref.read(tableSendingsProvider.notifier);
    _pending.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    final sendings = _sendings;
    scheduleMicrotask(() => sendings.stop(TableTap.playAgain));
    _pending.dispose();
    super.dispose();
  }

  /// A request that leads to another screen: busy until `/me/table/` names
  /// it, and not live again in between. Read before the table moves on (this
  /// screen goes with it), so the container, not the widget's ref.
  void _run(EndAct act) {
    if (_pending.busy) return;
    _act = act;
    final container = ProviderScope.containerOf(context, listen: false);
    if (act != EndAct.leave) _story(open: false);
    final notifier = ref.read(liveGameProvider(widget.gameId).notifier);
    unawaited(
      _pending.run(
        switch (act) {
          EndAct.playAgain => notifier.playAgain,
          EndAct.leave => notifier.leaveTable,
        },
        settle: (again) async {
          if (again) container.invalidate(myTableProvider);
          return readAnsweredIn(container, myTableProvider);
        },
      ),
    );
  }

  /// A tap that was lost is being sent again by itself (the line is back):
  /// its control is busy again, as if "Try again" was pressed. A Leave the
  /// player took back by staying: its line goes, and the foot is free.
  void _goesAgain(TableSending? was, TableSending? now) {
    if (_sendings.staying) return _pending.abandon();
    if (now == null || now.lost || was?.lost != true) return;
    if (now.code != widget.game?.me.lobbyCode) return;
    final act = switch (now.tap) {
      TableTap.leave => EndAct.leave,
      TableTap.playAgain => EndAct.playAgain,
      TableTap.start => null,
    };
    if (act == null) return;
    _pending.failed && _act == act ? unawaited(_pending.retry()) : _run(act);
  }

  /// The host has played again, and this phone has heard it.
  bool get _newGame =>
      ref.read(myTableProvider).value?.waitsAfter(widget.gameId) ?? false;

  /// "Play again" once there is a new game: to the table. Where the phone
  /// sits is read too, as a deal may have gone unheard. A Leave on its way
  /// leads elsewhere, and goes on.
  void _toTable() {
    if (_pending.busy) return;
    _story(open: false);
    ref.invalidate(myTableProvider);
  }

  /// A guest's "Play again": the mark set or cleared. It shows on the tap;
  /// one that gets no answer goes back and says so. One refused because the
  /// table has moved on counts as a tap after the news, but for a Leave
  /// tapped since.
  Future<void> _mark(bool again) async {
    setState(() => _markLost = null);
    if (_newGame) return _toTable();
    _asked = (on: again, steps: ref.read(localStepsProvider));
    try {
      final stands = await ref
          .read(liveGameProvider(widget.gameId).notifier)
          .setAgain(again);
      if (!stands) _endStory();
    } catch (_) {
      if (mounted) setState(() => _markLost = again);
    }
  }

  /// Ends What happened for a guest whose last tap was "Play again": not
  /// when it was opened since that tap, nor while a Leave is out, on its way
  /// or lost (it still goes by itself; a refused one does not).
  void _endStory() {
    final leaveLost =
        _act == EndAct.leave && (_pending.failure?.canRetry ?? false);
    if (!mounted || _pending.busy || leaveLost) return;
    if (!identical(_asked?.steps, ref.read(localStepsProvider))) return;
    _story(open: false);
  }

  static bool _marked(AsyncValue<LiveGame> game) => switch (game.value) {
    final game? => game.marksFor(game.me.playerId).marked(game.me.playerId),
    null => false,
  };

  /// The table waits again and this phone's mark is on, whichever came last:
  /// on to the table with the host. Not when the mark is on only because
  /// taking it back was lost.
  void _goWithHost() {
    if (!_newGame || _asked?.on != true) return;
    if (_marked(ref.read(liveGameProvider(widget.gameId)))) _endStory();
  }

  void _playAgain() => _newGame ? _toTable() : _run(EndAct.playAgain);

  void _tryAgain() {
    if (_markLost case final lost? when _pending.failure == null) {
      unawaited(_mark(lost));
    } else {
      unawaited(_pending.retry());
    }
  }

  /// What the foot says was not sent. With a [newGame] a mark or a Play again
  /// has nothing left to try, and its word goes; a Leave's stays.
  RequestFailure? _failure({required bool newGame}) {
    final failure = _pending.failure;
    if (newGame && (failure == null || _act == EndAct.playAgain)) return null;
    return failure ?? (_markLost == null ? null : RequestFailure.notSent);
  }

  void _story({required bool open}) {
    final code = widget.game?.me.lobbyCode;
    if (!mounted || code == null) return;
    ref
        .read(localStepsProvider.notifier)
        .storyOpen(lobbyCode: code, gameId: widget.gameId, open: open);
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    if (game != null && !game.me.isHost) {
      ref.listen(lobbyProvider(game.me.lobbyCode), (_, _) {});
    }
    ref.listen<TableSending?>(tableSendingsProvider, _goesAgain);
    ref.listen(
      myTableProvider.select((t) => t.value?.waitsAfter(widget.gameId)),
      (_, _) => _goWithHost(),
    );
    ref.listen(
      liveGameProvider(widget.gameId).select(_marked),
      (_, _) => _goWithHost(),
    );
    final outcome = game?.outcome;
    if (game == null || outcome == null) {
      return EndWaiting(failing: game?.outcomeFailing ?? false);
    }
    final me = game.me;
    final reveal = _reveal ??= ref
        .read(endRevealLatchProvider)
        .take(widget.gameId);
    final busy = _pending.busy ? _act : null;
    final marks = game.marksFor(me.playerId);
    final newGame = ref.watch(
      myTableProvider.select(
        (t) => t.value?.waitsAfter(widget.gameId) ?? false,
      ),
    );
    return EndBoardView(
      outcome: outcome,
      viewerId: me.playerId,
      isHost: me.isHost,
      // The host's name from the table; none when it is not there (then
      // nothing is said about who deals).
      hostName: me.seats.where((s) => s.id == me.hostId).firstOrNull?.name,
      reveal: reveal,
      stepTaught: ref.watch(learnedCuesProvider).contains(Cue.endStep),
      onStepTaught: () =>
          unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.endStep)),
      newGame: newGame,
      onStory: (open) => _story(open: open),
      busy: busy,
      failure: _failure(newGame: newGame),
      onTryAgain: _tryAgain,
      onPlayAgain: _playAgain,
      onLeave: () => _run(EndAct.leave),
      marks: marks,
      onMark: () => unawaited(_mark(!marks.marked(me.playerId))),
    );
  }
}
