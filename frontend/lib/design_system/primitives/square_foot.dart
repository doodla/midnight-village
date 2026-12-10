import 'package:flutter/widgets.dart';

import '../feel/phase_change.dart';
import '../layout/space.dart';
import '../skin/skin.dart';
import 'board_pieces.dart';

/// The foot of a day board (08's square, 09's vote): the cobbles under the
/// board ([BoardFoot]) and on them the screen's one action, [action], no
/// wider than the skin's `squareButtonWidest` and centred under the board on
/// any width of phone; on the rows right over it the players' name tags
/// ([tags], 08 and 09), and over those a failed send's quiet line ([notice], a
/// `Notice`), so the button is in one place in every state. It keeps clear
/// of the system bar itself. Plain, it is the same column with no cobbles
/// under it.
class SquareFoot extends StatelessWidget {
  const SquareFoot({super.key, required this.action, this.notice, this.tags});

  /// The screen's one button (a `PrimaryButton` in one of its forms).
  final Widget action;

  /// "Not sent." with its "Try again", where the last tap got no answer.
  final Widget? notice;

  /// The table's name tags (`PendingNames`), across the cobbles between the
  /// gutters.
  final Widget? tags;

  /// Over the cobbles' first row and under the button.
  static const edge = Space.xl;

  /// Between the rows on the cobbles.
  static const gap = Space.sm;

  /// The foot's height on this phone with no notice, [tags] tall rows of
  /// tags (none: no tags given) and an [action] as tall: known before
  /// anything is laid out.
  static double heightOf(
    BuildContext context, {
    required double tags,
    required double action,
  }) =>
      MediaQuery.paddingOf(context).bottom +
      2 * edge +
      (tags > 0 ? tags + gap : 0) +
      action;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.topCenter,
    children: [
      const Positioned.fill(child: BoardFoot(height: double.infinity)),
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
              if (tags case final tags?)
                ChangePart(name: ScreenPart.tag, child: tags),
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
