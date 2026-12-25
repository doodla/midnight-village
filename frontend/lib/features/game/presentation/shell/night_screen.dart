import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/faces/face_content.dart';
import '../../../../design_system/night/choose_prompt.dart';
import '../../../../design_system/night/night_board.dart';
import '../../../../design_system/night/night_frame.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/skin/dress.dart';
import '../../domain/game_me.dart';
import '../live_game.dart';
import '../stage_seconds.dart';
import 'own_stage.dart';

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
/// that view, its clock run out, while it says [onKeep] (`TableShell`).
class NightScreen extends ConsumerStatefulWidget {
  const NightScreen({
    super.key,
    required this.gameId,
    required this.game,
    this.kept,
    this.onKeep,
  });

  final String gameId;

  /// The game as the shell has it; null while its first `/me/` loads.
  final LiveGame? game;

  /// The turn the board is kept on, with the night's latest results.
  final GameMe? kept;

  final ValueChanged<BoardKeep>? onKeep;

  /// Whether [me] opens the board; else this is 05.
  static bool boardOpen(GameMe me) => me.inWindow && me.prompt != null;

  @override
  ConsumerState<NightScreen> createState() => _NightScreenState();
}

class _NightScreenState extends ConsumerState<NightScreen> with OwnStage {
  @override
  String get gameId => widget.gameId;

  @override
  LiveGame? handedBy(NightScreen widget) => widget.game;

  /// The board and 05 are two screens. A kept board hears on: its turn is over,
  /// its choose may not be.
  @override
  bool inStage(GameMe me) {
    if (widget.kept != null) return true;
    final handed = widget.game?.me;
    return me.phase == GamePhase.night &&
        handed != null &&
        NightScreen.boardOpen(me) == NightScreen.boardOpen(handed);
  }

  (GameMe, FaceContent)? _face;

  /// "You" on [prompt], [me]'s own: one object as long as [me] says the same,
  /// so a tap on its way does not build "You" again (a face has no `==`).
  FaceContent _faceOf(GameMe me, ChoosePrompt prompt) {
    if (_face?.$1 != me) _face = (me, me.report.you(prompt));
    return _face!.$2;
  }

  @override
  Widget build(BuildContext context) {
    final NightScreen(:kept, :onKeep) = widget;
    final (now, tap) = shown(
      (game) =>
          (kept == null ? game?.me : null, game?.tapOf(OutboxLane.choose)),
    );
    final me = kept ?? now;
    final prompt = me?.prompt;
    if (me == null || !NightScreen.boardOpen(me) || prompt == null) {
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
    return NightBoard(
      seats: me.seats,
      selfId: me.playerId,
      prompt: prompt,
      face: _faceOf(me, prompt),
      told: me.report.toldOn(prompt),
      became: me.report.became,
      took: me.report.tookOn(prompt, me.seats),
      // An untimed window (a debug setting): no number. A kept turn's window
      // is over, however it ended: 0.
      countdown: clock == null || kept == null ? clock : Countdown.over,
      extraSeconds: me.nightExtraSeconds,
      onChoose: (stage, picks) async =>
          (await notifier.choose(stage, picks)).forBoard,
      choose: switch (tap) {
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
    banner: NightBanner(
      title: CommonCopy.nightTitle,
      countdown: stageCountdown(
        ref.read(liveGameProvider(gameId).notifier),
        deadline: deadline,
      ),
    ),
    body: const SizedBox.shrink(),
  );
}
