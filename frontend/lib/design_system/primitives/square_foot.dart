import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../feel/phase_change.dart';
import '../layout/space.dart';
import '../skin/skin.dart';
import 'board_pieces.dart';
import 'screen_frame.dart';

/// The foot of a day board (08's square, 09's vote): the cobbles under the
/// board ([BoardFoot]) and on them the screen's one action, [action], no wider
/// than the skin's `squareButtonWidest` and centred under the board on any
/// width of phone; over it a failed send's quiet line ([notice], a `Notice`)
/// and what the screen lays over its button ([over], the whole width between
/// the gutters), so the button is in one place in every state. What stands
/// beside the button ([beside]) is a finger wide, in the middle of the room
/// between it and the page's right edge: a miss on one is not a tap on the
/// other ([_apart]). It keeps clear
/// of the system bar itself. Plain, it is the same column with no cobbles under
/// it.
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

  /// The least between the button and [beside], and [beside] and the edge.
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
            spacing: over == null ? gap : _apart,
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
    final page = widthOf(context) + 2 * Space.gutter;
    final beside = this.beside;
    final gutter = beside == null ? Space.gutter : Sizes.finger + 2 * _apart;
    final width = math.min(
      context.skin.parts.squareButtonWidest,
      page - 2 * gutter,
    );
    final button = Center(
      child: ChangePart(
        name: ScreenPart.foot,
        child: SizedBox(width: width, child: action),
      ),
    );
    if (beside == null) return button;
    return Stack(
      children: [
        button,
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          width: (page - width) / 2,
          child: Center(
            child: SizedBox(
              width: Sizes.finger,
              height: double.infinity,
              child: beside,
            ),
          ),
        ),
      ],
    );
  }
}
