import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../copy/role_text.dart';
import '../layout/set_words.dart';
import '../layout/space.dart';
import '../primitives/fit_line.dart';
import '../primitives/swap_arrows.dart';
import '../skin/skin.dart';
import '../skin/skin_type.dart';
import '../skin/werewolf_portrait.dart';
import '../models/role.dart';
import 'role_steps.dart';
import 'step_places.dart';
import 'step_rows.dart';

part 'role_steps_planner.dart';
part 'step_words_rows.dart';

/// Where everything on a role's card goes (`RoleStepsCard` draws it), from the
/// words as they measure, kept ([KeptMeasures]) from when the card was dealt.
///
/// The text is one size for every role on a phone: the largest at which the
/// fullest cards are in the room ([_Planner._shared]). The portrait is a card
/// with its art whole, and has what the words leave. Short of room, in this
/// order: the type steps down to the reading floor, the portrait gives up
/// width, large text is set smaller, and the words go under the portrait and
/// its picture. What is too tall even at the reading floor is planned taller
/// than its room, and slides (`RoleStepsCard`). Nothing is cut.
@immutable
class RoleStepsPlan {
  const RoleStepsPlan._({
    required this.size,
    required this.placed,
    required this.scale,
    required this.type,
    required this.nameStrip,
    required this.markStrip,
    required this.portraitStrip,
  });

  /// The plan of [steps] in [room] (its height infinite: as tall as it
  /// needs), at [scaler] (null: this place's text size). It fills the room's
  /// height, or (not [fill]) is as tall as it needs in it, and taller only
  /// where the text is large: that slides.
  factory RoleStepsPlan.of(
    BuildContext context,
    RoleSteps steps,
    Size room, {
    TextScaler? scaler,
    bool fill = true,
  }) {
    final type = context.skin.typography;
    final planner = _Planner(
      steps,
      room,
      type,
      Directionality.of(context),
      artShape: context.roleArt(steps.role).pixels.aspectRatio,
      fills: fill && room.height.isFinite,
      named: (MediaQuery.sizeOf(context).height * nameShare).clamp(
        type.headline.fontSize!,
        type.heroRole.fontSize!,
      ),
    );
    final scale = (scaler ?? MediaQuery.textScalerOf(context)).scale(1);
    return KeptMeasures.of((
      #roleSteps,
      steps,
      planner._place,
      scale,
    ), () => planner.best(scale));
  }

  final Size size;
  final List<Placed> placed;

  /// The text size it is set at.
  final double scale;
  final StepType type;

  /// The strip over the art of a small card with a player's name, of one with
  /// "Player" or "You", and of the portrait.
  final double nameStrip;
  final double markStrip;
  final double portraitStrip;

  double get _portrait => placed.whereType<PlacedPortrait>().first.at.width;

  double stripOf(String label) =>
      labelHow(label) == StepWords.mark ? markStrip : nameStrip;

  static StepWords labelHow(String label) =>
      label == RoleCopy.player || label == NightCopy.you
      ? StepWords.mark
      : StepWords.card;

  /// The paper of the portrait, and of a center card, round its art.
  static const portraitRim = 5.0;
  static const centerRim = 2.0;

  /// How far in a card's words are: a player's name; "Player" or "You".
  static const stripPad = 5.0;
  static const markPad = 3.0;

  /// The ribbon on a card that dies: its width, how far it hangs over the
  /// card's right and top edges, and what the name leaves it.
  static const ribbon = 18.0;
  static const ribbonOver = Offset(12, 5);
  static const ribbonRoom = 5.0;

  /// Between the ribbon and what is over it.
  static const ribbonClear = Space.xs;

  /// Between two of the center cards.
  static const centerGap = 3.0;

  /// The role's name, of the phone's height, between the skin's headline and
  /// its hero size: one size for every role, held or on the sheet.
  static const nameShare = 0.0385;

  static const look = Size(24, 12);
  static const swap = Size(28, 16);
}
