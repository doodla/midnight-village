import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../layout/space.dart';
import '../primitives/screen_frame.dart';
import '../primitives/swap_arrows.dart';
import '../primitives/tag_chip.dart';
import '../skin/skin.dart';
import 'role_steps.dart';
import 'role_steps_plan.dart';
import 'step_places.dart';
import 'step_pictures.dart';

/// A role's card as picture steps, the one drawing of it on 04, "You" at
/// night and the role sheet (03b): the name and its team, the player's own
/// card with what it does tonight pictured beside it, then a small card and
/// words for how it wins, and what is true by morning. Once the night is over
/// how it wins comes first, and a line whether the card may have moved is last.
/// Every role has the same places. [RoleStepsPlan] says where; this draws it,
/// on the paper it is given, in [height] exactly, or as tall as it needs: in
/// [most] where the text is not large. What does not fit in [height] at the
/// reading floor slides, and fades at its foot while there is more.
///
/// It says nothing to a screen reader: its caller does ([RoleSteps.spoken]).
class RoleStepsCard extends StatelessWidget {
  const RoleStepsCard(
    this.steps, {
    super.key,
    this.height,
    this.most,
    this.slide,
  });

  final RoleSteps steps;
  final double? height;
  final double? most;

  /// Slides it where it is taller than its [height].
  final ScrollController? slide;

  /// How far past its sides a card that slides is still drawn: the shadows of
  /// its small cards.
  static const _bleed = Space.md;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final room = Size(box.maxWidth, height ?? double.infinity);
      final plan = RoleStepsPlan.of(
        context,
        steps,
        Size(room.width, height ?? most ?? double.infinity),
        fill: height != null,
      );
      final card = SizedBox.fromSize(
        size: plan.size,
        child: MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(plan.scale)),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // The thread lies on the portrait and under the small card.
              for (final placed in [
                ...plan.placed.whereType<PlacedPortrait>(),
                ...plan.placed.whereType<PlacedThread>(),
                ...plan.placed.where(
                  (one) => one is! PlacedThread && one is! PlacedPortrait,
                ),
              ])
                Positioned.fromRect(
                  rect: placed.at,
                  child: _drawn(context, plan, placed),
                ),
            ],
          ),
        ),
      );
      return ExcludeSemantics(
        child: plan.size.height <= room.height
            ? card
            : SizedBox.fromSize(
                size: room,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      top: 0,
                      bottom: 0,
                      left: -_bleed,
                      right: -_bleed,
                      child: FadingScroll(
                        controller: slide,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: _bleed,
                          ),
                          child: card,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      );
    },
  );

  Widget _drawn(BuildContext context, RoleStepsPlan plan, Placed placed) {
    final type = context.skin.typography;
    switch (placed) {
      case PlacedThread():
        return const StepThread();
      case PlacedArrows():
        return CustomPaint(painter: SwapArrows(context.ground.text));
      case PlacedPortrait():
        return StepCard(
          steps.unseen == null ? steps.role : null,
          label: NightCopy.you,
          strip: plan.portraitStrip,
          style: plan.type.style(StepWords.word, type),
          rim: RoleStepsPlan.portraitRim,
        );
      case PlacedPiece(:final piece, :final aside):
        return StepPicture(piece, plan, aside: aside);
      case PlacedTag():
        return TagChip.team(steps.text.tag, team: steps.text.team);
      case PlacedWords(:final words, :final how, :final size):
        final style = plan.type.style(how, type);
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            words,
            maxLines: how == StepWords.name ? 1 : null,
            softWrap: how != StepWords.name,
            style: style.copyWith(
              color: context.ground.text,
              fontSize: style.fontSize! * size,
            ),
          ),
        );
    }
  }
}
