import 'package:material_ui/material_ui.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/primitives/board_pieces.dart' show BoardFoot;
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
import '../../domain/end_board_metrics.dart';
import '../end/end_board_art.dart';
import '../end/end_board_view.dart' show EndSky;
import 'card_frame.dart';

// The frames a game screen has while its `/me/` is not here (issue 10): each
// is the screen's own frame (ground, header, headline), so what arrives
// lands on a screen already there, with the one waiting body ([Waiting]) where
// the screen's content will be. The screen's data lands on it
// (`SceneSwitcher.landed`).

/// A game screen the table names with no game to draw it from (the screen
/// table never says so): the night's ground and the wait.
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
      child: Waiting(failing: failing, onRetry: onRetry, centred: true),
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
    board: (context, room) =>
        Waiting(failing: failing, onRetry: onRetry, centred: true),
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

/// The end board before the results have loaded, the same whoever waits: its
/// sky, its roof and its frame where 10 puts them under a banner of two lines
/// ([EndBoardArt.band]), nothing pinned on it yet, the cobbles at its foot,
/// and the wait ([Waiting]) hung under the roof. What is on the board comes
/// in over it (`TableChanges.endLands`). The lantern is out while the fetch is
/// failing; it is made again by itself until it succeeds.
class EndWaiting extends StatelessWidget {
  const EndWaiting({super.key, required this.failing});

  final bool failing;

  /// How much of the cobbles shows under the board: about what the board's
  /// foot takes, which goes by the results and is not known yet.
  static const cobbles = 200.0;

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
    final boardTop = band - EndMetrics.roof;
    final foot = cobbles + MediaQuery.paddingOf(context).bottom;
    return Stack(
      children: [
        Positioned.fill(
          child: EndSky(width: box.maxWidth, band: band),
        ),
        Positioned(
          left: EndMetrics.boardMargin / 2,
          right: EndMetrics.boardMargin / 2,
          top: boardTop,
          bottom: foot,
          child: ChangePart(
            name: ScreenPart.board,
            child: BoardFrame(
              child: Align(
                alignment: Alignment.topCenter,
                child: Waiting(failing: failing, centred: true),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ChangePart(
            name: ScreenPart.foot,
            child: BoardFoot(height: foot + EndMetrics.lip),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: boardTop - EndMetrics.roof,
          child: ChangePart(
            name: ScreenPart.header,
            child: LanternEdge(child: BoardRoof(width: box.maxWidth)),
          ),
        ),
      ],
    );
  }
}
