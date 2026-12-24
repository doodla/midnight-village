import 'package:flutter/widgets.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';

/// A night board's choose, held as the game holds it ([NightBoard.choose]),
/// for a board shown with no game under it.
class ChooseHeld extends StatefulWidget {
  const ChooseHeld({
    super.key,
    required this.prompt,
    required this.answer,
    required this.board,
  });

  final ChoosePrompt prompt;

  /// What the server answers; failing is no answer.
  final Future<ChooseAnswer> Function(String stage, List<NightPick> picks)
  answer;

  final NightBoard Function(
    ChooseState choose,
    Future<ChooseAnswer> Function(String stage, List<NightPick> picks) onChoose,
  )
  board;

  @override
  State<ChooseHeld> createState() => _ChooseHeldState();
}

class _ChooseHeldState extends State<ChooseHeld> {
  var _choose = ChooseState.none;

  /// The latest sending; an older one's answer, or an earlier turn's, is not
  /// this choose's.
  var _sends = 0;

  @override
  void didUpdateWidget(ChooseHeld old) {
    super.didUpdateWidget(old);
    if (old.prompt.stage == widget.prompt.stage &&
        old.prompt.turn == widget.prompt.turn) {
      return;
    }
    _sends++;
    _choose = ChooseState.none;
  }

  Future<ChooseAnswer> _send(String stage, List<NightPick> picks) async {
    final send = ++_sends;
    setState(() => _choose = ChooseState.sending);
    var answer = ChooseAnswer.notSent;
    try {
      answer = await widget.answer(stage, picks);
    } on StateError {
      // No answer.
    }
    if (mounted && send == _sends) {
      setState(
        () => _choose = switch (answer) {
          ChooseAnswer.taken || ChooseAnswer.already => ChooseState.landed,
          ChooseAnswer.stale => ChooseState.notStored,
          ChooseAnswer.refused => ChooseState.none,
          ChooseAnswer.notSent => ChooseState.lost,
        },
      );
    }
    return answer;
  }

  @override
  Widget build(BuildContext context) => widget.board(_choose, _send);
}
