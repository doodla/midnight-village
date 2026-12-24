import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../skin/skin_type.dart';
import 'role_steps.dart';

// What a role's card is made of once it is laid out (`RoleStepsPlan`): each
// thing with its place, and the type it is set in.

/// How the words of a role's card are set.
enum StepWords { over, name, label, line, sleep, card, word }

/// Something on a role's card, and where.
@immutable
sealed class Placed {
  const Placed(this.at);

  final Rect at;

  /// The same, further down.
  Placed down(double by);
}

/// Words in one of the card's styles, in [at]'s width.
final class PlacedWords extends Placed {
  const PlacedWords(super.at, this.words, this.how, {this.size = 1});

  final String words;
  final StepWords how;

  /// Of the style's size: a long name is set smaller to stay on its line.
  final double size;

  @override
  Placed down(double by) =>
      PlacedWords(at.translate(0, by), words, how, size: size);
}

/// The team tag.
final class PlacedTag extends Placed {
  const PlacedTag(super.at);

  @override
  Placed down(double by) => PlacedTag(at.translate(0, by));
}

/// The portrait: the player's own card, "You" on its strip.
final class PlacedPortrait extends Placed {
  const PlacedPortrait(super.at);

  @override
  Placed down(double by) => PlacedPortrait(at.translate(0, by));
}

/// A piece of a picture.
final class PlacedPiece extends Placed {
  const PlacedPiece(super.at, this.piece, {this.aside = false});

  final StepPiece piece;

  /// A card whose name stands beside its art, not over it.
  final bool aside;

  PlacedPiece moved(double right, double down) =>
      PlacedPiece(at.translate(right, down), piece, aside: aside);

  @override
  Placed down(double by) => moved(0, by);
}

/// The Hunter's thread, from the portrait's foot to the card that dies too.
final class PlacedThread extends Placed {
  const PlacedThread(super.at);

  @override
  Placed down(double by) => PlacedThread(at.translate(0, by));
}

/// The type a card is set in: the skin's styles, the gap between its parts
/// and the width of the art on its small cards.
enum StepType {
  large(gap: Space.md, art: 46),
  regular(gap: Space.smPlus, art: 42),
  compact(gap: Space.sm, art: 34),
  least(gap: Space.xs, art: 28);

  const StepType({required this.gap, required this.art});

  final double gap;
  final double art;

  TextStyle style(StepWords how, SkinType type) => switch (how) {
    StepWords.over => type.tag,
    StepWords.card => type.nameSmall,
    StepWords.word => type.name,
    StepWords.name => switch (this) {
      large => type.heroRole,
      regular || compact => type.display,
      least => type.headline,
    },
    StepWords.label => switch (this) {
      large || regular => type.heading,
      compact || least => type.name,
    },
    StepWords.line => switch (this) {
      large || regular => type.bodyLarge,
      compact || least => type.body,
    },
    StepWords.sleep => switch (this) {
      large || regular => type.display,
      compact || least => type.headline,
    },
  };
}
