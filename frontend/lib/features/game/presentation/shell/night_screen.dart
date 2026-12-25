import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/night/night_board.dart';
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
/// [TapOutcome.forBoard]). What the board shows of that choose is
/// [LiveGame.tapOf], handed down as one value ([NightBoard.choose]).
///
/// While this game's `/me/` has not loaded (a cold start in the night), or
/// shows no open window, this is 05: the board's own frame with no cards on
/// it ([NightWaitScreen]; first-time play spec, section 7: 05 shows only
/// while `/me/` loads).
///
/// [kept]: the board stays on a turn the table has moved past, drawn from
/// that view, while it says [onKeep] (`TableShell`). Once a card is up there
/// ([open]) and this phone has the next stage, the button says where the
/// touch leads, and the banner is that stage's: its title, its clock.
class NightScreen extends ConsumerWidget {
  const NightScreen({
    super.key,
    required this.gameId,
    required this.game,
    this.kept,
    this.open = false,
    this.onKeep,
  });

  final String gameId;

  /// The game as the shell has it; null while its first `/me/` loads.
  final LiveGame? game;

  /// The turn the board is kept on, with the night's latest results.
  final GameMe? kept;

  /// The kept board has a card up.
  final bool open;

  final ValueChanged<BoardKeep>? onKeep;

  BoardOnward? get _onward => switch (game?.me) {
    _ when !open => null,
    GameMe(phase: GamePhase.discussion) => (
      button: NightCopy.joinTheTalk,
      title: TalkCopy.headline,
    ),
    GameMe(inWindow: true, :final prompt?)
        when prompt.stage != kept?.prompt?.stage =>
      (
        button: prompt.sleeps || prompt.used
            ? NightCopy.backToSleep
            : NightCopy.takeMyTurn,
        title: prompt.kind.title,
      ),
    _ => null,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = kept ?? game?.me;
    final prompt = me?.prompt;
    if (me == null || !me.inWindow || prompt == null) {
      return NightWaitScreen(
        gameId: gameId,
        deadline: me?.inWindow ?? false ? me!.deadline : null,
      );
    }
    final notifier = ref.read(liveGameProvider(gameId).notifier);
    final onward = _onward;
    final running = onward == null ? me : game!.me;
    return NightBoard(
      seats: me.seats,
      selfId: me.playerId,
      prompt: prompt,
      face: me.report.you(prompt),
      told: me.report.toldOn(prompt),
      became: me.report.became,
      took: me.report.tookOn(prompt, me.seats),
      // An untimed stage (a debug setting): no number.
      countdown: stageCountdown(
        notifier,
        deadline: running.deadline,
        startedAt: running.stageStartedAt,
      ),
      onward: onward,
      over: kept != null,
      extraSeconds: me.nightExtraSeconds,
      onPick: notifier.pick,
      held: game?.pickHeld ?? false,
      onChoose: (stage, picks) async =>
          (await notifier.choose(stage, picks)).forBoard,
      choose: switch (game?.tapOf(OutboxLane.choose)) {
        TapState.none || null => ChooseState.none,
        TapState.sending => ChooseState.sending,
        TapState.lost => ChooseState.lost,
        TapState.landed => ChooseState.landed,
        TapState.notStored => ChooseState.notStored,
      },
      onKeep: onKeep,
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
