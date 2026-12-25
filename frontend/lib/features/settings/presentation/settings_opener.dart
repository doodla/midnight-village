import 'package:flutter/widgets.dart';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/feel/press.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/primitives/art_picture.dart';
import '../../../design_system/primitives/foot_row.dart';
import '../../../design_system/primitives/sound_board.dart';
import '../../../design_system/skin/skin.dart';

/// What opens this phone's settings, and closes them: a worn iron cog on a
/// target a finger's size. Where it lies is `SettingsLayer`'s; it is one
/// piece, so it can be moved or drawn anew without touching a screen.
class SettingsOpener extends StatelessWidget {
  const SettingsOpener({super.key, required this.open, required this.onTap});

  /// The settings are open now (a screen reader hears it).
  final bool open;

  /// Null while it is out of sight: it offers no press then.
  final VoidCallback? onTap;

  static const side = Sizes.finger;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    expanded: open,
    label: SettingsCopy.spoken,
    excludeSemantics: true,
    onTap: onTap,
    child: Pressable(
      builder: (context, press, cog) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: TapRegion(
          groupId: SoundBoard.touches,
          child: PressSink(press: press, by: PressSink.dip, child: cog),
        ),
      ),
      child: SizedBox.square(
        dimension: side,
        child: Padding(
          padding: const EdgeInsets.all(FootRow.clear),
          child: ArtPicture(context.skin.art.cog),
        ),
      ),
    ),
  );
}
