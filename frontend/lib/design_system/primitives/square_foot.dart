import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../feel/phase_change.dart';
import '../feel/stays.dart';
import '../layout/space.dart';
import '../skin/skin.dart';
import 'board_pieces.dart';
import 'screen_frame.dart';

/// The foot of a day board (08's square, 09's vote): the cobbles under the
/// board ([BoardFoot]) and on them the screen's one action, [action], no wider
/// than the skin's `squareButtonWidest` and centred under the board on any
/// width of phone; over it a failed send's quiet line ([notice], a `Notice`)
/// and what the screen lays over its button ([over], the whole width between
/// the gutters), so the button is in one place in every state. It keeps clear
/// of the system bar itself. Plain, it is the same column with no cobbles under
/// it.
class SquareFoot extends StatelessWidget {
  const SquareFoot({super.key, required this.action, this.notice, this.over});

  /// The screen's one button (a `PrimaryButton` in one of its forms).
  final Widget action;

  /// "Not sent." with its "Try again", where the last tap got no answer.
  final Widget? notice;

  /// Next over the button (09's tags of those still to vote).
  final Widget? over;

  /// Over the cobbles' first row and under the button.
  static const edge = Space.xl;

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
      const Positioned.fill(
        child: Stays(
          name: #cobbles,
          child: BoardFoot(height: double.infinity),
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            edge,
            Space.gutter,
            edge,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: gap,
            children: [
              if (notice case final notice?) Center(child: notice),
              if (over case final over?) Center(child: over),
              Center(
                child: ChangePart(
                  name: ScreenPart.foot,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: context.skin.parts.squareButtonWidest,
                    ),
                    child: SizedBox(width: double.infinity, child: action),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}
