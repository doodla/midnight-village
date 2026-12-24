import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/night/night_board.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/primitives/clock_banner.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/skin/ground.dart';
import '../../../../design_system/skin/skin.dart';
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
/// shows no open window, this is 05: the sleeping village under the clock
/// banner (first-time play spec, section 7: 05 shows only while `/me/` loads).
///
/// [kept]: the board stays on a turn the table has moved past, drawn from
/// that view, its clock run out, while it says [onKeep] (`TableShell`). Once
/// a card is up there ([open]) and this phone has the next stage, the button
/// says where the touch leads and the clock is gone.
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

  Words? get _onward => switch (game?.me) {
    _ when !open => null,
    GameMe(phase: GamePhase.discussion) => NightCopy.joinTheTalk,
    GameMe(inWindow: true, :final prompt)
        when prompt?.stage != kept?.prompt?.stage =>
      NightCopy.backToSleep,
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
    final clock = stageCountdown(
      notifier,
      deadline: me.deadline,
      startedAt: me.stageStartedAt,
    );
    final onward = _onward;
    return NightBoard(
      seats: me.seats,
      selfId: me.playerId,
      prompt: prompt,
      face: me.report.you(prompt),
      told: me.report.toldOn(prompt),
      became: me.report.became,
      took: me.report.tookOn(prompt, me.seats),
      // An untimed window (a debug setting): no number. A kept turn's window
      // is over, however it ended: 0, and none beside the way onward.
      countdown: onward != null
          ? null
          : clock == null || kept == null
          ? clock
          : Countdown.over,
      onward: onward,
      extraSeconds: me.nightExtraSeconds,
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

/// 05: the village sleeps, nothing to do. The number shows only when the
/// server's deadline is known; while `/me/` loads there is none.
class NightWaitScreen extends ConsumerWidget {
  const NightWaitScreen({super.key, required this.gameId, this.deadline});

  final String gameId;
  final DateTime? deadline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    return ScreenFrame(
      ground: GroundKind.night,
      topArt: skin.art.sleepingVillage,
      topSlot: ClockBanner(
        title: CommonCopy.nightTitle,
        countdown: stageCountdown(
          ref.read(liveGameProvider(gameId).notifier),
          deadline: deadline,
        ),
      ),
      body: const SizedBox.shrink(),
    );
  }
}
