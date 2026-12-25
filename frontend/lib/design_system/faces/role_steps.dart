import 'package:flutter/foundation.dart';

import '../copy/copy.dart';
import '../copy/role_text.dart';
import '../models/role.dart';
import 'role_examples.dart';

/// One piece of the picture beside the portrait on a role's card.
@immutable
sealed class StepPiece {
  const StepPiece();

  /// What makes two pieces the same picture.
  Object? get _said;

  @override
  bool operator ==(Object other) =>
      other is StepPiece &&
      other.runtimeType == runtimeType &&
      other._said == _said;

  @override
  int get hashCode => Object.hash(runtimeType, _said);
}

/// A look: a gapped arrow at the card looked at.
final class LookPiece extends StepPiece {
  const LookPiece();

  @override
  Object? get _said => null;
}

/// A swap: an arrow each way.
final class SwapPiece extends StepPiece {
  const SwapPiece();

  @override
  Object? get _said => null;
}

/// The moon: a role that sleeps.
final class MoonPiece extends StepPiece {
  const MoonPiece();

  @override
  Object? get _said => null;
}

/// A word in the picture: "or" between two choices.
final class WordPiece extends StepPiece {
  const WordPiece(this.word);

  final String word;

  @override
  Object? get _said => word;
}

/// A small card: [role] face up, or face down (null), [label] on its strip,
/// the death ribbon on it when [dead].
final class CardPiece extends StepPiece {
  const CardPiece(this.role, {required this.label, this.dead = false});

  final RoleId? role;
  final String label;
  final bool dead;

  @override
  Object? get _said => (role, label, dead);
}

/// The three cards in the center, side by side, always seen as three: a role
/// face up, null face down.
final class CenterPiece extends StepPiece {
  const CenterPiece([this.left, this.middle, this.right]);

  /// The three with these face up, each by its place.
  factory CenterPiece.seen(List<(int, RoleId)> cards) {
    RoleId? at(int place) =>
        cards.where((card) => card.$1 == place).firstOrNull?.$2;
    return CenterPiece(at(0), at(1), at(2));
  }

  final RoleId? left;
  final RoleId? middle;
  final RoleId? right;

  List<RoleId?> get cards => [left, middle, right];

  @override
  Object? get _said => (left, middle, right);
}

/// A role's card as picture steps (`RoleStepsCard` draws it): the role's
/// [text], the picture of what it does tonight ([act]), and the small card
/// beside each of its other rows. Every role's card has the same places.
@immutable
class RoleSteps {
  const RoleSteps(
    this.text, {
    required this.act,
    this.over,
    this.told,
    this.unseen,
  });

  /// [role] as it was dealt, in a game with the roles [inGame] ([RoleText.of]);
  /// [live]: on the night board ([actOf]).
  factory RoleSteps.of(RoleId role, {Set<RoleId>? inGame, bool live = false}) {
    final text = RoleText.of(role, inGame: inGame);
    return RoleSteps(text, act: actOf(text, live: live));
  }

  /// The same where no night is being played (03b).
  factory RoleSteps.sheet(RoleId role, {Set<RoleId>? inGame}) {
    final text = RoleText.sheet(role, inGame: inGame);
    return RoleSteps(text, act: actOf(text));
  }

  final RoleText text;

  /// Beside the portrait, starting at it.
  final List<StepPiece> act;

  /// Small, over the name: "You are now", or what the turn did.
  final String? over;

  /// The card was taken without a look: this line stands where the role's
  /// name and team do, and the player's own card lies face down.
  final String? unseen;

  /// What [act] adds that the words do not say, for a screen reader: the
  /// partners by name.
  final String? told;

  RoleId get role => text.role;

  /// The same with [line] under the words of tonight.
  RoleSteps also(String line) => RoleSteps(
    text.tonight([...text.night.lines, line]),
    act: act,
    over: over,
    told: told,
    unseen: unseen,
  );

  /// What [text]'s role does at night; the cards shown as an example are
  /// [examplesFor] its set. [live]: while the night is played, where a face on
  /// the Insomniac's own card would read as what she saw: it lies face down.
  static List<StepPiece> actOf(RoleText text, {bool live = false}) =>
      switch (text.role) {
        RoleId.werewolf || RoleId.minion => const [LookPiece(), _werewolf],
        RoleId.mason => const [
          LookPiece(),
          CardPiece(RoleId.mason, label: RoleCopy.player),
        ],
        RoleId.seer => [
          const LookPiece(),
          CardPiece(_examples(text)[0], label: RoleCopy.player),
          const WordPiece(NightCopy.seerOr),
          CenterPiece(_examples(text)[1], _examples(text)[2]),
        ],
        RoleId.robber => [
          const SwapPiece(),
          CardPiece(_examples(text).single, label: RoleCopy.player),
        ],
        RoleId.troublemaker => const [
          CardPiece(null, label: RoleCopy.player),
          SwapPiece(),
          CardPiece(null, label: RoleCopy.player),
        ],
        RoleId.drunk => const [SwapPiece(), CenterPiece()],
        RoleId.insomniac => [
          const LookPiece(),
          CardPiece(live ? null : _examples(text).single, label: NightCopy.you),
        ],
        RoleId.doppelganger => [
          const LookPiece(),
          CardPiece(_examples(text).single, label: RoleCopy.player),
        ],
        RoleId.hunter ||
        RoleId.villager ||
        RoleId.tanner => const [MoonPiece()],
      };

  static List<RoleId?> _examples(RoleText text) =>
      examplesFor(text.role, text.inGame, became: text.became);

  static const _werewolf = CardPiece(RoleId.werewolf, label: RoleCopy.player);

  /// Beside "If the vote kills you": the player voted for, dead too.
  static const voteCard = CardPiece(null, label: RoleCopy.player, dead: true);

  /// Beside "You win".
  CardPiece get winCard => switch (role) {
    RoleId.werewolf => const CardPiece(RoleId.werewolf, label: NightCopy.you),
    RoleId.minion => _werewolf,
    RoleId.tanner => const CardPiece(
      RoleId.tanner,
      label: NightCopy.you,
      dead: true,
    ),
    RoleId.robber || RoleId.drunk when text.taken => _villageWins,
    RoleId.doppelganger when text.taken => const CardPiece(
      null,
      label: NightCopy.you,
    ),
    RoleId.drunk => const CardPiece(null, label: NightCopy.you),
    RoleId.robber || RoleId.doppelganger => CardPiece(
      _examples(text).single,
      label: NightCopy.you,
    ),
    _ => _villageWins,
  };

  static const _villageWins = CardPiece(
    RoleId.werewolf,
    label: RoleCopy.player,
    dead: true,
  );

  /// Every word on the card, in reading order, for a screen reader.
  List<String> get spoken => [
    ?over,
    ...unseen == null ? [role.displayName, text.tag] : [unseen!],
    for (final part in text.parts)
      if (part != text.night) ...[
        ?part.label,
        ...part.lines,
      ] else if (part.lines.isNotEmpty || told != null) ...[
        part.label!,
        ?told,
        ...part.lines,
      ],
  ];

  @override
  bool operator ==(Object other) =>
      other is RoleSteps &&
      other.role == role &&
      other.over == over &&
      other.told == told &&
      other.unseen == unseen &&
      listEquals(other.act, act) &&
      other.winCard == winCard &&
      listEquals(other.text.lines, text.lines);

  @override
  int get hashCode => Object.hash(
    role,
    over,
    told,
    unseen,
    Object.hashAll(act),
    winCard,
    Object.hashAll(text.lines),
  );
}
