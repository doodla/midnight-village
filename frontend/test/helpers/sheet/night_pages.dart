import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/night_frame.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/teach/teach_once.dart';
import 'package:midnight_village/design_system/teach/teaching_hold.dart';
import 'package:midnight_village/features/game/presentation/shell/card_frame.dart';

import '../choose_held.dart';
import 'sheet_data.dart';

// 04 Your card, 05 between, 06 the night board, to the first-time play spec,
// each as a phone of a recorded game had it (sheet_data.dart).

/// 04: the dealt card, face down; the whole role card while held; "Ready"
/// locked until the card has been turned (a tap on it replays the hold cue);
/// the count on it.
class CardPage extends StatefulWidget {
  const CardPage({super.key, required this.viewer, this.look});

  final Viewer viewer;

  /// The viewer's own `/me/` in the look stage (its card and the count);
  /// game 7's Ana's count with [viewer]'s card when not given.
  final Map<String, dynamic>? look;

  @override
  State<CardPage> createState() => _CardPageState();
}

class _CardPageState extends State<CardPage> {
  /// Game 7's look stage: who has looked, as the server counts it.
  late final _count = _countOf(
    (widget.look ?? recordedMe('me_look_stage'))['progress']
        as Map<String, dynamic>,
  );
  static String _countOf(Map<String, dynamic> look) =>
      CommonCopy.progress.fill({'d': look['done'], 'n': look['needed']});
  late final _face = widget.look == null
      ? widget.viewer.card
      : NightReport.fromMe(widget.look!).card;
  final _replay = CueReplay();
  var _revealed = false;

  @override
  void dispose() {
    _replay.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CardFrame(
    dress: Dress.paper,
    countdown: const Countdown.held(19),
    board: (context, room) => TeachingHold(
      target: CardCopy.headline,
      face: _face,
      replay: _replay,
      inPlace: true,
      reach: ScreenFrame.overActions,
      onRevealed: () => setState(() => _revealed = true),
      cover: (teaching) => FaceDownCard(
        size: FaceDownSize.hero,
        cardWidth: math.min(room.maxWidth, HeldFace.maxWidth),
        cardHeight: room.maxHeight,
        hold: teaching,
      ),
    ),
    actions: [
      if (_revealed)
        PrimaryButton(
          label: CardCopy.ready,
          detail: _count,
          roomForDetail: true,
          onPressed: () {},
          size: ButtonSize.large,
        )
      else
        PrimaryButton.locked(
          label: CardCopy.readyLocked,
          detail: _count,
          roomForDetail: true,
          onLockedTap: _replay.replay,
          size: ButtonSize.large,
        ),
    ],
  );
}

/// 05: while the night's next screen loads; nothing to do.
class WaitPage extends StatelessWidget {
  const WaitPage({super.key});

  @override
  Widget build(BuildContext context) => const NightFrame(
    dress: Dress.paper,
    title: CommonCopy.nightTitle,
    countdown: Countdown.held(19),
    body: SizedBox.shrink(),
  );
}

/// 06: the night board, as [viewer]'s phone had it in the recorded game,
/// or at that game's [table] changed (`tableOf`). With [fails] the choose
/// gets no answer (the phone is offline).
class BoardPage extends StatelessWidget {
  const BoardPage({
    super.key,
    required this.viewer,
    this.table,
    this.textScale = 1,
    this.fails = false,
    this.secondsLeft = 14,
    this.share,
    this.dress,
  });

  /// How the board is dressed; null: as the live screen (`NightBoard.defaultDress`).
  final Dress? dress;

  final Viewer viewer;
  final Map<String, dynamic> Function(Map<String, dynamic> me)? table;
  final double textScale;
  final bool fails;

  /// What the clock's number says.
  final int secondsLeft;

  /// How much of the window the clock's line shows left; null, none known.
  final double? share;

  @override
  Widget build(BuildContext context) {
    final me = table?.call(viewer.nightMe) ?? viewer.nightMe;
    final prompt = ChoosePrompt.fromMe(me);
    return MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: ChooseHeld(
        prompt: prompt,
        answer: (_, _) async =>
            fails ? ChooseAnswer.notSent : ChooseAnswer.taken,
        board: (choose, onChoose) => NightBoard(
          seats: NightSeat.seatsOf(me),
          selfId: selfIn(me),
          prompt: prompt,
          face: NightReport.fromMe(me).you(prompt),
          countdown: Countdown.held(secondsLeft, share: share),
          dress: dress,
          choose: choose,
          onChoose: onChoose,
        ),
      ),
    );
  }
}
