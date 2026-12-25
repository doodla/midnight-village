import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../skin/skin_type.dart';
import 'role_steps.dart';

// What a role's card is made of once it is laid out (`RoleStepsPlan`): each
// thing with its place, and the type it is set in.

/// How the words of a role's card are set: on a small card's strip a player's
/// name is a [card], and "Player" or "You" a [mark].
enum StepWords { over, name, label, line, sleep, card, mark, word }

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

/// The swap's arrows before the words that the card may have moved.
final class PlacedArrows extends Placed {
  const PlacedArrows(super.at);

  @override
  Placed down(double by) => PlacedArrows(at.translate(0, by));
}

/// The type a card is set in: the skin's styles, the gap between its parts,
/// the least width of the art on its small cards, on one with its name beside
/// it and on the three in the center, the moon, and the paper round a small
/// card's art. The role's name is not set by it: that is one size on a phone
/// (`RoleStepsPlan`).
enum StepType {
  large(gap: Space.md, art: 46, aside: 28, center: 28, moon: 60, rim: 3),
  regular(gap: Space.smPlus, art: 42, aside: 26, center: 26, moon: 54, rim: 3),
  compact(gap: Space.sm, art: 34, aside: 23, center: 26, moon: 44, rim: 2),
  least(gap: Space.xs, art: 28, aside: 20, center: 24, moon: 28, rim: 2);

  const StepType({
    required this.gap,
    required this.art,
    required this.aside,
    required this.center,
    required this.moon,
    required this.rim,
  });

  final double gap;
  final double art;
  final double aside;
  final double center;
  final double moon;
  final double rim;

  TextStyle style(StepWords how, SkinType type) => switch (how) {
    StepWords.over => type.tag,
    StepWords.card => type.nameSmall,
    StepWords.mark => switch (this) {
      large || regular => type.nameSmall,
      compact ||
      least => type.nameSmall.copyWith(fontSize: ReadingFloor.caption),
    },
    StepWords.word => type.name,
    StepWords.name => type.heroRole,
    StepWords.label => switch (this) {
      large || regular => type.heading,
      compact || least => type.name,
    },
    StepWords.line => switch (this) {
      large || regular => type.bodyLarge,
      compact || least => type.body,
    },
    // One step over its heading, so the two never read as one line.
    StepWords.sleep => switch (this) {
      large || regular => type.headline,
      compact || least => type.heading,
    },
  };
}
