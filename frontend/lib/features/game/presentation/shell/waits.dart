import 'package:material_ui/material_ui.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/primitives/sliced_art.dart';
import '../../../../design_system/primitives/clock_banner.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/primitives/waiting_sign.dart';
import '../../../../design_system/skin/ground.dart';
import '../../../../design_system/skin/ground_scope.dart';
import '../../../../design_system/primitives/hanging_lantern.dart';
import '../../../../design_system/primitives/screen_lantern.dart';
import '../../../../design_system/skin/skin.dart';
import '../end/end_board_art.dart';
import '../end/end_board_view.dart' show EndSky;
import 'card_frame.dart';
import 'table_changes.dart';

// The frames a game screen has while its `/me/` is not here (issue 10): each
// is the screen's own frame (ground, header, headline), so what arrives
// lands on a screen already there, with the one waiting body ([Waiting]) where
// the screen's content will be. The screen's data lands on it
// (`SceneSwitcher.landed`).

/// How far left of the middle the lantern of [GameWait] and [CardWait] hangs:
/// clear of the night village's spire, its swing included.
const _besideTheSpire = 40.0;

/// A night this phone missed the deal of, or a game of no known stage, that
/// cannot be read: the night's ground and the wait.
class GameWait extends StatelessWidget {
  const GameWait({super.key, required this.failing, required this.onRetry});

  final bool failing;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ScreenFrame(
    ground: GroundKind.night,
    dress: Dress.paper,
    body: Align(
      alignment: Alignment.topCenter,
      child: ChangePart(
        name: ScreenPart.board,
        child: Waiting(
          failing: failing,
          onRetry: onRetry,
          centred: true,
          aside: _besideTheSpire,
        ),
      ),
    ),
  );
}

/// 04 while its `/me/` loads: the card's own frame ([CardFrame]) with no
/// number yet and, where the card will be, the wait; the card lands on it
/// (`TableChanges.cardLands`).
class CardWait extends StatelessWidget {
  const CardWait({super.key, required this.failing, required this.onRetry});

  final bool failing;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => CardFrame(
    dress: Dress.paper,
    countdown: null,
    boardAt: Alignment.topCenter,
    board: (context, room) => Waiting(
      failing: failing,
      onRetry: onRetry,
      centred: true,
      aside: _besideTheSpire,
    ),
  );
}

/// 08 while its `/me/` loads: the frame the talk is laid in, the clock
/// banner with no number yet (no deadline is known, and none is assumed).
/// The wait is where the board will be.
class TalkWait extends StatelessWidget {
  const TalkWait({
    super.key,
    required this.failing,
    required this.onRetry,
    required this.onDown,
  });

  final bool failing;
  final VoidCallback onRetry;

  /// Every finger that lands, the button's too.
  final PointerDownEventListener onDown;

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: onDown,
    child: ScreenFrame(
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
              child: Waiting(
                failing: failing,
                centred: true,
                after:
                    ChangeScope.maybeOf(context)?.change?.name ==
                        TableChanges.voteEnds.name
                    ? Motion.voteEnds
                    : Motion.signAfter,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
