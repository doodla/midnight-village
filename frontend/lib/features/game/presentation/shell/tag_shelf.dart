import 'package:flutter/widgets.dart';

import '../../../../design_system/layout/space.dart';
import '../../domain/game_me.dart';
import 'pending_names.dart';

/// 04's foot while the seals say who is still to look: the button on its
/// own row at the foot, where it is in every state and at every count, and
/// the seals ([PendingNames]) on the rows right over it, in the room the
/// table's seals take, so the card is one size all through the stage and
/// nothing moves as seals turn.
class TagShelf extends StatelessWidget {
  const TagShelf(
    this.me, {
    super.key,
    required this.button,
    this.gone = const {},
  });

  final GameMe me;
  final Widget button;
  final Set<int> gone;

  /// Between the card and the foot.
  static const underCard = Space.xs;

  /// Between the last row of seals and the button.
  static const overButton = Space.xxs;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: overButton,
    children: [
      PendingNames(me, gone: gone),
      button,
    ],
  );
}
