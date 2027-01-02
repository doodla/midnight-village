import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/bold_board.dart';
import '../../../../design_system/board/bold_night.dart';
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/night/night_board.dart';
import '../../../../design_system/night/night_card_link.dart';
import '../../../../design_system/night/night_frame.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/skin/dress.dart';
import '../../domain/game_me.dart';
import '../live_game.dart';
import '../stage_seconds.dart';

/// The night (06), wired to the server: [NightBoard] fed from `/me/` (the
/// seats, this phone's prompt, the face of "You", the seconds left by the
/// server's deadline) and its Choose sent through the game's outbox
/// ([LiveGameNotifier.choose], answered as the board reads it,
/// [TapOutcome.forBoard]). Each tapped card goes there too, unconfirmed
/// ([LiveGameNotifier.pick]). What the board shows of that choose is
/// [LiveGame.tapOf], handed down as one value ([NightBoard.choose]).
///
/// While this game's `/me/` has not loaded (a cold start in the night), or
/// shows no open window, this is 05: the board's own frame with no cards on
/// it ([NightWaitScreen]; first-time play spec, section 7: 05 shows only
/// while `/me/` loads).
///
/// [kept]: the board stays on a turn the table has moved past, drawn from
/// that view, its clock run out, while it says [onKeep] (`TableShell`).
class NightScreen extends ConsumerWidget {
  const NightScreen({
    super.key,
    required this.gameId,
    required this.game,
    this.kept,
    this.onKeep,
    this.failing = false,
    this.offline = false,
    this.onRetry,
    this.link,
  });

  /// The painted board ([BoldNight]) in place of today's: the one place the
  /// switch is read. It is its own wait, from before the first `/me/` on.
  static bool get bold =>
      (kDebugMode ? debugBold : null) ?? (boldBoard || boldBoardTried);

  /// The switch for a test, which no released build reads.
  @visibleForTesting
  static bool? debugBold;

  final String gameId;

  /// The game as the shell has it; null while its first `/me/` loads.
  final LiveGame? game;

  /// The turn the board is kept on, with the night's latest results.
  final GameMe? kept;

  final ValueChanged<BoardKeep>? onKeep;

  /// The painted board's: the first `/me/` cannot be read; [onRetry] reads it
  /// now, for a phone that is [offline] too.
  final bool failing;
  final VoidCallback? onRetry;

  /// The painted board's: this phone does not reach the server.
  final bool offline;

  /// Hands the board's open card to the talk.
  final NightCardLink? link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = kept ?? game?.me;
    final prompt = me?.prompt;
    final notifier = ref.read(liveGameProvider(gameId).notifier);
    if (me == null || !me.inWindow || prompt == null) {
      final deadline = me?.inWindow ?? false ? me!.deadline : null;
      if (bold) {
        return BoldNight.waiting(
          game: gameId,
          countdown: stageCountdown(notifier, deadline: deadline),
          failing: failing,
          offline: offline,
          onRetry: onRetry,
        );
      }
      return NightWaitScreen(gameId: gameId, deadline: deadline);
    }
    final clock = stageCountdown(
      notifier,
      deadline: me.deadline,
      startedAt: me.stageStartedAt,
    );
    final face = me.report.you(prompt);
    final told = me.report.toldOn(prompt);
    final took = me.report.tookOn(prompt, me.seats);
    // An untimed window (a debug setting): no number. A kept turn's window
    // is over, however it ended: 0.
    final countdown = clock == null || kept == null ? clock : Countdown.over;
    Future<ChooseAnswer> onChoose(String stage, List<NightPick> picks) async =>
        (await notifier.choose(stage, picks)).forBoard;
    final choose = switch (game?.tapOf(OutboxLane.choose)) {
      TapState.none || null => ChooseState.none,
      TapState.sending => ChooseState.sending,
      TapState.lost => ChooseState.lost,
      TapState.landed => ChooseState.landed,
      TapState.notStored => ChooseState.notStored,
    };
    if (bold) {
      return BoldNight(
        game: gameId,
        seats: me.seats,
        selfId: me.playerId,
        prompt: prompt,
        face: face,
        told: told,
        became: me.report.became,
        took: took,
        countdown: countdown,
        extraSeconds: me.nightExtraSeconds,
        onPick: notifier.pick,
        held: game?.pickHeld ?? false,
        onChoose: onChoose,
        choose: choose,
        onKeep: onKeep,
        offline: offline,
        onRetry: onRetry,
      );
    }
    return NightBoard(
      seats: me.seats,
      selfId: me.playerId,
      prompt: prompt,
      face: face,
      told: told,
      became: me.report.became,
      took: took,
      countdown: countdown,
      extraSeconds: me.nightExtraSeconds,
      onPick: notifier.pick,
      held: game?.pickHeld ?? false,
      onChoose: onChoose,
      choose: choose,
      onKeep: onKeep,
      link: link,
    );
  }
}

/// 05: the board's frame ([NightFrame]), empty of cards, the same whoever
/// waits: the cards land on a place already there. The number shows only when
/// the server's deadline is known; while `/me/` loads there is none.
class NightWaitScreen extends ConsumerWidget {
  const NightWaitScreen({super.key, required this.gameId, this.deadline});

  final String gameId;
  final DateTime? deadline;

  @override
  Widget build(BuildContext context, WidgetRef ref) => NightFrame(
    dress: Dress.paper,
    title: CommonCopy.nightTitle,
    countdown: stageCountdown(
      ref.read(liveGameProvider(gameId).notifier),
      deadline: deadline,
    ),
    body: const SizedBox.shrink(),
  );
}
