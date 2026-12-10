import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/game_me.dart';
import 'pending_names.dart';

/// 04's foot while the tags say who is still to look: the button on its own
/// row at the foot, where it is in every state and at every count, and the
/// tags ([PendingNames]) on the rows right over it, in the room every tag
/// named takes, so the card is one size all through the stage and nothing
/// moves as tags fold into seals.
class TagShelf extends StatelessWidget {
  const TagShelf(
    this.me, {
    super.key,
    required this.button,
    this.gone = const {},
    this.size = TagSize.full,
  });

  final GameMe me;
  final Widget button;
  final Set<int> gone;
  final TagSize size;

  /// Between the card and the foot: close, so five names at 14 on two rows
  /// and the button leave the card its reading floor on a 360x640 phone.
  static const underCard = Space.xs;

  /// Between the last row of tags and the button.
  static const overButton = Space.xxs;

  /// The least the body of 04 takes with every name drawn at [size]: the
  /// card at the least its held face reads at, the tags, and the button
  /// set to say the longest of [labels].
  static double leastLook(
    BuildContext context,
    GameMe me, {
    required TagSize size,
    required List<Words> labels,
  }) {
    final width =
        math.min(MediaQuery.sizeOf(context).width, ScreenFrame.maxWidth) -
        2 * Space.gutter;
    return context.skin.parts.lookLeastCard +
        underCard +
        PendingNames.roomAcross(context, me, width, size: size) +
        overButton +
        PrimaryButton.leastFor(context, labels, size: ButtonSize.large).height;
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: overButton,
    children: [
      PendingNames(me, gone: gone, size: size),
      button,
    ],
  );
}
