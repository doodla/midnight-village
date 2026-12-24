part of 'copy.dart';

// Part of the app's words (`copy.dart` exports it; its rules and budgets
// read this file as they read that one): 08's My night, held.

/// 08's My night, held: the one sentence under the night's picture (a name
/// list is joined with ", " and [and]), and what a screen reader hears of
/// each card. Slept, did nothing, the Troublemaker and no Werewolves are the
/// night faces' own lines.
abstract final class NightStoryCopy {
  static const and = Words._('and');
  static const seerPlayer = Template("{name}'s card was the {role}.");
  static const seerCenter = Words._('You saw 2 center cards.');
  static const robbed = Template("You took {name}'s card, the {role}.");

  /// The same where the card they gave lies face down, so no card on the
  /// picture says who they are.
  static const robberTook = Template("You, the Robber, took {name}'s card.");
  static const drunk = Template('You, the Drunk, took the {pos} card.');
  static const now = Template('Your card is now the {role}.');

  static const still = Template('Your card is still the {role}.');
  static const werewolves = Template('You and {names} are the Werewolves.');
  static const onlyWerewolf = Words._('You are the only Werewolf.');
  static const minion = Template('{names} are the Werewolves.');
  static const minionOne = Template('{names} is the Werewolf.');
  static const masons = Template('You and {names} are the Masons.');
  static const onlyMason = Words._('You are the only Mason.');

  /// The Doppelganger's: whom she copied and what she became. Two may hold
  /// the role, so it is never "the".
  static const copied = Template('You copied {copied} and became {role}.');

  /// Hers when she copied the Insomniac, who looks last: her card still plays
  /// as the Insomniac, or is another by now.
  static const copiedStill = Template(
    'You copied {copied} and are still {role}.',
  );
  static const copiedNow = Template(
    'You copied {copied}; your card now: {role}.',
  );

  /// Hers when the copy went on to its own turn at once: what she became,
  /// then what it did.
  static const copiedSaw = Template(
    "You became {role}, then saw {name}'s card.",
  );
  static const copiedCenter = Template(
    'You became {role}, then saw 2 center cards.',
  );
  static const copiedTook = Template(
    "You became {role}, then took {name}'s card.",
  );
  static const copiedSwapped = Template(
    'You became {role}, then swapped {a} and {b}.',
  );
  static const copiedDrunk = Template(
    'You became {role}, then took the {pos} card.',
  );
  static const copiedMinion = Template(
    'You became {role}, then saw the Werewolves.',
  );
  static const copiedMinionOne = Template(
    'You became {role}, then saw the Werewolf.',
  );
  static const copiedNone = Template(
    'You became {role}; there were no Werewolves.',
  );
  static const copiedNothing = Template('You became {role}, then did nothing.');

  /// One of a role that more than one may hold: "a Seer", "an Insomniac".
  static const one = Template('a {role}');
  static const oneVowel = Template('an {role}');

  /// Under the roles in the deck that may have moved your card since you last
  /// knew it (their cards say who), and the whole of it for a screen reader.
  static const moved = Words._('may have moved your card');
  static const movedBy = Template('{roles} may have moved your card.');

  /// A screen reader's picture: each card, by who held it.
  static const cardUp = Template('{who}: {role}.');
  static const cardDown = Template('{who}: face down.');
}
