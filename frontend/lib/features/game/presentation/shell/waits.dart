import 'package:material_ui/material_ui.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/primitives/primary_button_kinds.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/primitives/sliced_art.dart';
import '../../../../design_system/primitives/clock_banner.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/primitives/waiting_sign.dart';
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/ground.dart';
import '../../../../design_system/skin/ground_scope.dart';
import '../../../../design_system/primitives/hanging_lantern.dart';
import '../../../../design_system/primitives/screen_lantern.dart';
import '../../../../design_system/skin/skin.dart';
import '../end/end_board_art.dart';
import '../end/end_board_view.dart' show EndSky;
import 'your_card_screen.dart';

// The frames a game screen has while its `/me/` is not here (issue 10): each
// is the screen's own frame (ground, header, headline), so what arrives
// lands on a screen already there, with the one waiting body ([Waiting]) where
// the screen's content will be. The screen's data lands on it
// (`SceneSwitcher.lands`).

/// A game screen the table names with no game to draw it from (the screen
/// table never says so): the night's ground and the wait.
class GameWait extends StatelessWidget {
  const GameWait({super.key, required this.failing, required this.onRetry});

  final bool failing;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ScreenFrame(
    ground: GroundKind.night,
    body: Align(
      alignment: Alignment.topCenter,
      child: Waiting(failing: failing, onRetry: onRetry, centred: true),
    ),
  );
}

/// 04 while its `/me/` loads: 04's frame, the clock banner with no number
/// yet, and the wait on a board the card's size where 04 lays its card
/// (`CardPlace`), over a foot the button's height. The nightfall stands the
/// board over its moon as it would the card; the card comes in its place.
class CardWait extends StatelessWidget {
  const CardWait({super.key, required this.failing, required this.onRetry});

  final bool failing;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ScreenFrame(
    ground: GroundKind.night,
    dress: Dress.paper,
    topScene: LayeredSceneId.nightVillage,
    topArtLayout: TopArtLayout.backdrop,
    fitsHeight: true,
    topSlot: const ClockBanner(title: CardCopy.headline, countdown: null),
    body: CardPlace(
      card: (width, height) => SizedBox(
        width: width,
        height: height,
        child: BoardFrame(
          child: Align(
            alignment: Alignment.topCenter,
            child: Waiting(failing: failing, onRetry: onRetry, centred: true),
          ),
        ),
      ),
    ),
    actions: [SizedBox(height: ButtonSize.large.primaryHeight)],
  );
}

/// 08 while its `/me/` loads: the frame the talk is laid in, the clock
/// banner with no number yet (no deadline is known, and none is assumed).
/// The wait is where the board will be.
class TalkWait extends StatelessWidget {
  const TalkWait({super.key, required this.failing, required this.onRetry});

  final bool failing;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ScreenFrame(
    ground: GroundKind.night,
    dress: Dress.paper,
    bleed: true,
    topSlot: const ClockBanner(title: TalkCopy.headline, countdown: null),
    fitsHeight: true,
    minBodyHeight: context.skin.parts.squareLeastBody,
    // On the board, where the square will be.
    body: ChangePart(
      name: ScreenPart.board,
      child: BoardFrame(
        child: Align(
          alignment: Alignment.topCenter,
          child: Waiting(failing: failing, onRetry: onRetry, centred: true),
        ),
      ),
    ),
  );
}

/// 09 while its `/me/` loads: the clock banner with no number yet, and the
/// wait on the board, where the slips will be.
class VoteWait extends StatelessWidget {
  const VoteWait({super.key, required this.failing, required this.onRetry});

  final bool failing;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ScreenFrame(
    ground: GroundKind.night,
    dress: Dress.paper,
    bleed: true,
    topSlot: const ClockBanner(title: VoteCopy.headline, countdown: null),
    fitsHeight: true,
    minBodyHeight: context.skin.parts.squareLeastBody,
    body: ChangePart(
      name: ScreenPart.board,
      child: BoardFrame(
        child: Align(
          alignment: Alignment.topCenter,
          child: Waiting(failing: failing, onRetry: onRetry, centred: true),
        ),
      ),
    ),
  );
}

/// The end board before the results have loaded: 10's own picture as it
/// rests (the dusk sky, the gallows and the roofs, as tall as under a banner
/// of two lines) and the wait ([Waiting]) hung in the open from its foot,
/// where the board will stand. The lantern is out while the fetch is
/// failing; it is made again by itself until it succeeds.
class EndWaiting extends StatelessWidget {
  const EndWaiting({super.key, required this.failing});

  final bool failing;

  @override
  Widget build(BuildContext context) => DressScope(
    dress: Dress.paper,
    child: FrameMark(
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: ChangeScope.maybeOf(context)?.ground == null
              ? context.skin.night.ground
              : const Color(0x00000000),
          body: GroundScope(
            ground: GroundKind.night,
            child: ScreenLantern(child: LayoutBuilder(builder: _page)),
          ),
        ),
      ),
    ),
  );

  Widget _page(BuildContext context, BoxConstraints box) {
    final band = EndBoardArt.band(context, box.maxHeight);
    return Stack(
      children: [
        Positioned.fill(
          child: EndSky(width: box.maxWidth, band: band),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LanternEdge(child: SizedBox(height: band)),
            ChangePart(
              name: ScreenPart.board,
              child: Waiting(failing: failing, centred: true),
            ),
          ],
        ),
      ],
    );
  }
}
