import 'package:material_ui/material_ui.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/double_press.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/sound_board.dart';
import '../../../../design_system/primitives/square_foot.dart';
import '../../domain/game_me.dart';

/// On 08's cobbles: the one button, how many are ready under its words; it
/// stays pressed down once this phone is ready.
class TalkFoot extends StatelessWidget {
  const TalkFoot({
    super.key,
    required this.me,
    required this.tap,
    required this.buttonKey,
    required this.onReady,
  });

  final GameMe me;
  final ButtonTap tap;

  /// On the button: where no card lies.
  final GlobalKey buttonKey;
  final VoidCallback onReady;

  @override
  Widget build(BuildContext context) {
    final progress = me.progress;
    final count = progress == null
        ? null
        : CommonCopy.progress.fill({'d': progress.done, 'n': progress.needed});
    final button = me.ready ?? false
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
      action: DoublePressOnce(key: buttonKey, child: button),
      beside: const SoundBoard(),
    );
  }
}
