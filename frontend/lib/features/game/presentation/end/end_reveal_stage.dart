import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/one_light.dart';
import '../../domain/end_board.dart';
import '../../domain/end_board_metrics.dart';
import '../../domain/end_reveal.dart';
import 'end_board_window.dart';
import 'end_cards.dart';
import 'end_reveal.dart';

/// The dead up big, in front of the whole page: the roof, and on a low screen
/// the foot down to "Play again". Laid out after the board, whose plan and
/// place it reads from the reveal's driver; gone when the board is settled. It
/// takes no touch and says nothing: the board's own cards do.
class RevealStage extends StatelessWidget {
  const RevealStage({super.key, required this.screen});

  final Size screen;

  @override
  Widget build(BuildContext context) => Positioned(
    // The lowest of the page's parts, so a change of screen draws it last.
    left: 0,
    right: 0,
    bottom: 0,
    height: 0,
    child: ChangePart(
      name: ScreenPart.front,
      child: IgnorePointer(
        child: ExcludeSemantics(child: LayoutBuilder(builder: _stage)),
      ),
    ),
  );

  Widget _stage(BuildContext context, BoxConstraints _) {
    final driver = EndRevealScope.maybeOf(context);
    final plan = driver?.plan, reveal = driver?.reveal;
    if (driver == null || plan == null || reveal == null) {
      return const SizedBox.shrink();
    }
    if (!reveal.anyHanged) return const SizedBox.shrink();
    const origin = EndBoardWindow.origin;
    return OneLightScope(
      light: OneLight(plan.light + origin),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            top: driver.windowTop - reveal.scroll - screen.height,
            width: screen.width,
            height: plan.boardHeight + EndMetrics.roof,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final pick in plan.picks)
                  if (driver.has(RevealBeat.tie, card: pick.pickId))
                    Positioned.fill(
                      child: _fromUnder(
                        driver,
                        plan,
                        pick.pickId,
                        RevealTie(
                          driver: driver,
                          plan: plan,
                          pick: pick,
                          origin: origin,
                        ),
                      ),
                    ),
                // Each with its HANGED on it: a card that comes up later
                // passes in front of both.
                for (final id in reveal.dead)
                  Positioned.fill(
                    child: _fromUnder(
                      driver,
                      plan,
                      id,
                      _dead(driver, plan, id),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _dead(EndRevealDriver driver, EndBoardPlan plan, int id) {
    final reveal = driver.reveal!, card = plan.card(id);
    const origin = EndBoardWindow.origin;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fromRect(
          rect: reveal.up[id]!.shift(origin),
          child: RevealHanged(
            driver: driver,
            card: card,
            face: EndCardView.faceOf(
              card,
              plan,
              up: reveal,
              litAt: reveal.big[id]!.first,
            ),
          ),
        ),
        if (driver.has(RevealBeat.stamp, card: id))
          Positioned.fromRect(
            rect: reveal.big[id]!.first.shift(origin),
            child: RevealStamp(driver: driver, card: card),
          ),
      ],
    );
  }

  /// [child], what is drawn of the card [id], cut by the window while the card
  /// lies in it ([_FromUnderTheEave]).
  Widget _fromUnder(
    EndRevealDriver driver,
    EndBoardPlan plan,
    int id,
    Widget child,
  ) {
    if (!plan.scrolls) return child;
    final seen = EndMetrics.roof + driver.reveal!.scroll;
    return ClipRect(
      clipper: _FromUnderTheEave(
        driver,
        id,
        window: Rect.fromLTWH(0, seen, screen.width, plan.seenAtTop),
        by: screen.height,
        lowest: seen + (driver.playAt ?? screen.height),
      ),
      child: child,
    );
  }
}

/// On a board that scrolls a slot may lie partly under the eave or the foot:
/// its card comes out from under them as it leaves, and goes back under as it
/// lands, instead of standing in front of them from one frame to the next.
/// Never over "Play again" ([lowest]).
class _FromUnderTheEave extends CustomClipper<Rect> {
  _FromUnderTheEave(
    this.driver,
    this.card, {
    required this.window,
    required this.by,
    required this.lowest,
  }) : super(reclip: driver.clock);

  final EndRevealDriver driver;
  final int card;
  final Rect window;

  /// How far out the clip opens on every side.
  final double by;
  final double lowest;

  /// How far up a card is once nothing cuts it.
  static const _clearAt = 0.35;

  @override
  Rect getClip(Size size) {
    final up = (liftedOf(driver, card) / _clearAt).clamp(0.0, 1.0);
    final open = window.inflate(by * Motion.fall.transform(up));
    return Rect.fromLTRB(
      open.left,
      open.top,
      open.right,
      math.min(open.bottom, lowest),
    );
  }

  @override
  bool shouldReclip(_FromUnderTheEave old) =>
      driver != old.driver ||
      card != old.card ||
      window != old.window ||
      lowest != old.lowest;
}
