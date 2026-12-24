import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../design_system/feel/haptics.dart';
import '../../../../../design_system/standin/standin_art.dart';
import '../../../../../design_system/teach/learned_store.dart';
import '../../../../lobby/presentation/where_am_i_provider.dart';
import '../../../data/stage_requests.dart';
import '../../../domain/game_me.dart';
import '../../live_game.dart';
import '../../stage_seconds.dart';
import 'standin_board.dart';

/// The one [StandinBoard] wired to the live game: what it draws is
/// [LiveGame]'s and what is tapped on it goes to [LiveGameNotifier], as
/// today's screens do.
class StandinLive extends ConsumerStatefulWidget {
  const StandinLive({
    super.key,
    required this.gameId,
    required this.game,
    required this.phase,
    required this.failing,
    required this.onRetry,
  });

  final String gameId;
  final LiveGame? game;
  final StandinPhase phase;
  final bool failing;
  final VoidCallback onRetry;

  @override
  ConsumerState<StandinLive> createState() => _StandinLiveState();
}

class _StandinLiveState extends ConsumerState<StandinLive>
    implements StandinActions {
  LiveGameNotifier get _notifier =>
      ref.read(liveGameProvider(widget.gameId).notifier);

  OutboxLane get _lane =>
      widget.phase == StandinPhase.vote ? OutboxLane.vote : OutboxLane.ready;

  @override
  void pick(int? playerId) => unawaited(_notifier.pickVote(playerId));

  @override
  void give(int? playerId) {
    if (_notifier.voteDeclined == null) Haptics.light(context);
    unawaited(_notifier.lockVote(playerId));
  }

  @override
  void ready({required bool on}) => unawaited(_notifier.setReady(on));

  @override
  void nightShown() => unawaited(_notifier.acknowledgeNightResults());

  @override
  void nightRead() =>
      unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.myNight));

  @override
  void sendAgain() => unawaited(_notifier.retry(_lane));

  @override
  Future<void> again() async {
    final container = ProviderScope.containerOf(context, listen: false);
    if (widget.game?.me.isHost ?? false) {
      await _notifier.playAgain();
      container.invalidate(myTableProvider);
    } else {
      await _notifier.setAgain(true);
    }
  }

  @override
  Countdown? clockOf(GameMe me) => stageCountdown(
    _notifier,
    deadline: me.deadline,
    startedAt: me.stageStartedAt,
  );

  static bool _lockTaken(LiveGame game) {
    final item = game.outbox.current(OutboxLane.vote);
    final request = item?.request;
    return item?.leg == Leg.confirming &&
            request is VoteRequest &&
            request.lock ||
        (game.server.myVote?.locked ?? false);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(liveGameProvider(widget.gameId), (_, next) {
      final game = next.value;
      if (widget.phase == StandinPhase.vote &&
          game != null &&
          _lockTaken(game)) {
        ref.read(learnedCuesProvider.notifier).learn(Cue.voteLock);
      }
    });
    return StandinBoard(
      phase: widget.phase,
      me: widget.game?.me,
      outcome: widget.game?.outcome,
      unsent: widget.game?.unsent.contains(_lane) ?? false,
      failing: widget.failing,
      onRetry: widget.onRetry,
      actions: this,
    );
  }
}
