import 'package:flutter/widgets.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/primitives/clock_banner.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/skin/ground.dart';

/// 04's frame: the night's village behind the whole screen, the clock banner
/// with the headline, and in the middle of the room under it the screen's
/// board. `YourCardScreen` lays the card there and its wait (`CardWait`) the
/// lantern, so the card lands on a place already there.
class CardFrame extends StatelessWidget {
  const CardFrame({
    super.key,
    this.dress,
    required this.countdown,
    required this.board,
    this.actions = const [],
  });

  /// `ScreenFrame.dress`; null: as the screen above it.
  final Dress? dress;

  /// Null: no number (no deadline is known).
  final Countdown? countdown;

  /// What stands in the middle, given the room between the banner and the
  /// foot.
  final Widget Function(BuildContext context, BoxConstraints room) board;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => ScreenFrame(
    ground: GroundKind.night,
    dress: dress,
    topScene: LayeredSceneId.nightVillage,
    topArtLayout: TopArtLayout.backdrop,
    topStands: true,
    fitsHeight: true,
    bodyOver: true,
    topSlot: ClockBanner(title: CardCopy.headline, countdown: countdown),
    body: LayoutBuilder(
      builder: (context, room) => Center(
        child: ChangePart(name: ScreenPart.board, child: board(context, room)),
      ),
    ),
    actions: actions,
  );
}
