import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../feel/phase_change.dart';
import '../layout/space.dart';
import 'board_pieces.dart';
import 'foot_row.dart';
import 'screen_frame.dart';

/// The foot of a day board (08's square, 09's vote): the cobbles under the
/// board ([BoardFoot]) and on them the screen's one action, [action], as wide
/// as every screen's big button ([FootRow]) and centred under the board; over
/// it a failed send's quiet line ([notice], a `Notice`) and what the screen lays
/// over its button ([over], the whole width between the gutters), so the button
/// is in one place in every state. What stands beside the button ([beside]) is a
/// finger wide and as far from the page's right edge as the settings' cog is
/// from its left: a miss on one is not a tap on the other ([_apart]). It keeps
/// clear of the system bar itself. Plain, it is the same column with no cobbles
/// under it.
class SquareFoot extends StatelessWidget {
  const SquareFoot({
    super.key,
    required this.action,
    this.notice,
    this.over,
    this.beside,
  });

  /// The screen's one button (a `PrimaryButton` in one of its forms).
  final Widget action;

  /// "Not sent." with its "Try again", where the last tap got no answer.
  final Widget? notice;

  /// Next over the button (09's tags of those still to vote).
  final Widget? over;

  /// Right of the button (08's horn).
  final Widget? beside;

  /// Over the cobbles' first row and under the button.
  static const edge = Space.xl;

  /// The least between the button and [beside].
  static const _apart = Space.md;

  /// Between the rows on the cobbles.
  static const gap = Space.sm;

  /// The width between the gutters, which [over] has.
  static double widthOf(BuildContext context) =>
      math.min(MediaQuery.sizeOf(context).width, ScreenFrame.maxWidth) -
      2 * Space.gutter;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.topCenter,
    children: [
      const Positioned.fill(child: BoardFoot(height: double.infinity)),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: edge),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: gap,
            children: [
              for (final line in [?notice, ?over])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                  child: Center(child: line),
                ),
              _row(context),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _row(BuildContext context) {
    final width = FootRow.widthOf(context);
    final button = Center(
      child: ChangePart(
        name: ScreenPart.foot,
        child: SizedBox(
          width: width,
          child: UntilFootTaken(child: action),
        ),
      ),
    );
    final beside = this.beside;
    if (beside == null) return button;
    final room = (widthOf(context) + 2 * Space.gutter - width) / 2;
    return Stack(
      children: [
        button,
        Positioned(
          top: 0,
          bottom: 0,
          right: math.min(FootRow.edge, room - Sizes.finger - _apart),
          width: Sizes.finger,
          child: UntilFootTaken(child: beside),
        ),
      ],
    );
  }
}
