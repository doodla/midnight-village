import 'package:flutter/widgets.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/clock_banner.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/skin/ground.dart';

/// 04's frame: the night's village behind the whole screen, the clock banner
/// with the headline, and in the room under it the screen's board.
/// `YourCardScreen` lays the card there and its wait (`CardWait`) the
/// lantern, so the card lands on a place already there.
class CardFrame extends StatelessWidget {
  const CardFrame({
    super.key,
    this.dress,
    this.title = CardCopy.headline,
    required this.countdown,
    required this.board,
    this.boardAt = Alignment.center,
    this.actionGap = Space.mdPlus,
    this.actions = const [],
    this.underActions,
  });

  /// `ScreenFrame.dress`; null: as the screen above it.
  final Dress? dress;

  final Words title;

  /// Null: no number (no deadline is known).
  final Countdown? countdown;

  /// What stands in the room between the banner and the foot, given that
  /// room. It folds and stands on its own foot, so it is no taller than what
  /// it shows.
  final Widget Function(BuildContext context, BoxConstraints room) board;

  /// Where in that room the [board] is.
  final Alignment boardAt;

  /// `ScreenFrame.actionGap`.
  final double actionGap;
  final List<Widget> actions;

  /// `ScreenFrame.underActions`: it brings [underFoot] itself.
  final Widget? underActions;

  // The game's column is wider than it is tall, even after limiting
  // its width. Give the card the spare margins without moving it into
  // a scrollable or replacing its gesture detector on a resize.
  static bool tight(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    return window.width > window.height &&
        window.height - MediaQuery.paddingOf(context).vertical <
            ScreenFrame.maxWidth;
  }

  /// Between the [actions] and the screen's edge.
  static double underFoot(BuildContext context) =>
      (tight(context) ? Space.sm : Space.screenBottom) +
      MediaQuery.paddingOf(context).bottom;

  /// How tall the [actions] may be for the [board] under [title] to keep
  /// [least].
  static double footMost(
    BuildContext context, {
    required Words title,
    required double least,
  }) {
    final margins = tight(context)
        ? Space.xxs + Space.xs
        : ScreenFrame.underSlot + ScreenFrame.overActions;
    return MediaQuery.sizeOf(context).height -
        underFoot(context) -
        ClockBanner.heightOf(context, title) -
        margins -
        least;
  }

  @override
  Widget build(BuildContext context) => ScreenFrame(
    ground: GroundKind.night,
    dress: dress,
    topScene: LayeredSceneId.nightVillage,
    topArtLayout: TopArtLayout.backdrop,
    topStands: true,
    fitsHeight: true,
    bodyOver: true,
    tightMargins: actions.isNotEmpty && tight(context),
    topSlot: ClockBanner(title: title, countdown: countdown),
    body: LayoutBuilder(
      builder: (context, room) => Align(
        alignment: boardAt,
        child: ChangePart(name: ScreenPart.board, child: board(context, room)),
      ),
    ),
    actionGap: actionGap,
    actions: actions,
    underActions: underActions,
    actionsAir: underActions == null ? null : underFoot(context),
  );
}
