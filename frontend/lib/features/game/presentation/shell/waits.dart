import 'package:material_ui/material_ui.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/face_down_card.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/primitives/sliced_art.dart';
import '../../../../design_system/primitives/clock_banner.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/primitives/waiting_sign.dart';
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/ground.dart';
import '../../../../design_system/skin/skin.dart';
import 'your_card_screen.dart';

// The frames a game screen has while its `/me/` is not here (issue 10): each
// is the screen's own frame (ground, header, headline), so what arrives
// lands on a screen already there, with the one waiting body ([Waiting]) where
// the screen's content will be. The shell crossfades them into the screen.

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

/// Where the lanterns hang on a screen whose header is the night's village
/// laid as a backdrop (04 and the end board's wait): from the picture's lower
/// edge, measured from the top of the body.
const double hangsFromVillage = 322;

/// 04 while its `/me/` loads: 04's frame, the clock banner with no number
/// yet, the card face down where 04 lays it (`CardPlace`), its locked
/// button, and the wait hung from the banner in front of the card. The
/// nightfall stands this card in front of its moon when the card's data is
/// late; the data swaps in in place.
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
    body: Stack(
      children: [
        Positioned.fill(
          child: CardPlace(
            card: (width, height) => FaceDownCard(
              size: FaceDownSize.hero,
              cardWidth: width,
              cardHeight: height,
            ),
          ),
        ),
        // Hung from the clock banner, over the card's margin.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Waiting(failing: failing, onRetry: onRetry, centred: true),
        ),
      ],
    ),
    actionGap: Space.lg,
    actions: [
      PrimaryButton.locked(
        label: CardCopy.readyLocked,
        onLockedTap: () {},
        size: ButtonSize.large,
      ),
    ],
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
    body: BoardFrame(
      child: Align(
        alignment: Alignment.topCenter,
        child: Waiting(failing: failing, onRetry: onRetry, centred: true),
      ),
    ),
  );
}

/// The end board before the results have loaded: the night's village as the
/// header and the wait ([Waiting]: its lantern, out while the fetch is
/// failing; it is made again by itself until it succeeds), so the board
/// arrives into a place.
class EndWaiting extends StatelessWidget {
  const EndWaiting({super.key, required this.failing});

  final bool failing;

  @override
  Widget build(BuildContext context) => ScreenFrame(
    ground: GroundKind.night,
    topScene: LayeredSceneId.nightVillage,
    topArtLayout: TopArtLayout.backdrop,
    fitsHeight: true,
    // Hung from the picture's lower edge.
    body: Stack(
      children: [
        Positioned(
          top: hangsFromVillage,
          left: 0,
          right: 0,
          child: Waiting(failing: failing, centred: true),
        ),
      ],
    ),
  );
}
