import 'package:flutter/widgets.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/double_press.dart';
import '../../../../design_system/feel/knock.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/sound_board.dart';
import '../../../../design_system/primitives/square_foot.dart';
import '../../domain/game_me.dart';
import '../../domain/knock.dart';

/// 08's foot, on the cobbles: the one button, how many are ready under its
/// words; it stays pressed down once this phone is ready.
class TalkFoot extends StatelessWidget {
  const TalkFoot({
    super.key,
    required this.button,
    required this.me,
    required this.tap,
    required this.onReady,
    required this.knock,
    required this.cardOpen,
  });

  /// The button's place, for the card that lands above it.
  final Key button;
  final GameMe me;
  final ButtonTap tap;
  final VoidCallback onReady;

  /// The last knock the table heard ([KnockNod]).
  final Knock? knock;

  /// My night is open in their hand.
  final bool cardOpen;

  @override
  Widget build(BuildContext context) {
    final progress = me.progress;
    final count = progress == null
        ? null
        : CommonCopy.progress.fill({'d': progress.done, 'n': progress.needed});
    final ready = me.ready ?? false
        ? PrimaryButton.on(
            label: TalkCopy.readyToVote,
            detail: count,
            roomForDetail: true,
            roomForMark: true,
            tap: tap,
            tries: TalkCopy.takeBack,
            onPressed: onReady,
          )
        : PrimaryButton(
            label: TalkCopy.readyToVote,
            detail: count,
            roomForDetail: true,
            roomForMark: true,
            tap: tap,
            stays: true,
            onPressed: onReady,
          );
    return SquareFoot(
      action: KnockNod(
        key: button,
        knocks: knock.on(me.playerId),
        cardOpen: cardOpen,
        child: DoublePressOnce(child: ready),
      ),
      beside: const SoundBoard(),
    );
  }
}
