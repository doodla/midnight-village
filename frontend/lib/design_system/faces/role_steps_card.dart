import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../primitives/tag_chip.dart';
import '../skin/skin.dart';
import 'role_steps.dart';
import 'role_steps_plan.dart';
import 'step_places.dart';
import 'step_pictures.dart';

/// A role's card as picture steps, the one drawing of it on 04, "You" at
/// night and the role sheet (03b): the name and its team, the player's own
/// card with what it does tonight pictured beside it, then a small card and
/// words for how it wins, and what is true by morning. Every role has the same
/// places. [RoleStepsPlan] says where; this draws it, on the paper it is given,
/// in [height] exactly (null: as tall as it needs).
///
/// It says nothing to a screen reader: its caller does ([RoleSteps.spoken]).
class RoleStepsCard extends StatelessWidget {
  const RoleStepsCard(this.steps, {super.key, this.height});

  final RoleSteps steps;
  final double? height;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final room = Size(box.maxWidth, height ?? double.infinity);
      final plan = RoleStepsPlan.of(context, steps, room);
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
        child: plan.size.width <= room.width && plan.size.height <= room.height
            ? card
            : SizedBox(
                width: room.width,
                height: room.height,
                child: FittedBox(alignment: Alignment.topCenter, child: card),
              ),
      );
    },
  );

  Widget _drawn(BuildContext context, RoleStepsPlan plan, Placed placed) {
    final type = context.skin.typography;
    switch (placed) {
      case PlacedThread():
        return const StepThread();
      case PlacedPortrait():
        return StepCard(
          steps.role,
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
