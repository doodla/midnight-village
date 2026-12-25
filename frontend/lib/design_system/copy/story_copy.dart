part of 'copy.dart';

// Part of the app's words (`copy.dart` exports it; its rules and budgets
// read this file as they read that one): 08's My night, held.

/// 08's My night, held: the one sentence under the night's picture (a name
/// list is joined with ", " and [and]), and what a screen reader hears of
/// each card. Slept, did nothing, the Troublemaker and no Werewolves are the
/// night faces' own lines.
abstract final class NightStoryCopy {
  static const and = Words._('and');
  static const seerPlayer = Template("{name}'s card was {role}.");
  static const seerCenter = Words._('You saw 2 center cards.');
  static const robbed = Template("You took {name}'s card and became {role}.");
  static const drunk = Template('You took the {pos} card, unseen.');

  /// The Insomniac's, by the card she was dealt: she looks last.
  static const stayed = Template('You are still the {role}.');
  static const changed = Template('Swapped! You are now {role}.');

  /// On the card while it is still night, for a new card this phone showed.
  static const became = Template('You are now {role}.');

  /// After [became], [robbed], [copiedTook] or [changed]: the new card's text
  /// tells of a turn that is not this player's ([RoleText.unplayed]); the
  /// second once the night is over.
  static const unplayed = Words._("You don't do its night action.");
  static const wasUnplayed = Words._("You didn't do its night action.");

  /// The caption over the card a step gave you: it is yours now.
  static const nowCard = Words._('Now');

  /// [stayed] on her card while it is still night.
  static const still = Template('Your card is still the {role}.');
  static const werewolves = Template('You and {names} were the Werewolves.');

  /// A Werewolf with no partner, by night and after it. "Started as": a
  /// Doppelganger who copied the Drunk may hold a center Werewolf by then.
  static const onlyWerewolf = Words._('No other player started as a Werewolf.');
  static const minion = Template('{names} were the Werewolves.');
  static const minionOne = Template('{names} was the Werewolf.');
  static const masons = Template('You and {names} were the Masons.');

  /// A Mason alone: on the card at night, and once the night is over.
  static const onlyMason = Words._('You are the only Mason.');
  static const wasOnlyMason = Words._('You were the only Mason.');

  /// Two whole sentences as one line.
  static const both = Template('{first} {then}');

  /// The Doppelganger's: whom she copied and what she became. Two may hold
  /// the role, so it is never "the".
  static const copied = Template('You copied {copied} and became {role}.');

  /// Hers when she copied the Insomniac and her own card is still there; any
  /// other card is [changed].
  static const copiedStill = Template(
    'You copied {copied} and are still {role}.',
  );

  /// Hers when the copy went on to its own turn at once: a start, then what
  /// it did. The start is what she became, beside her own card and the one she
  /// copied; with whom she copied where her own card is not drawn; and with
  /// little room whom alone.
  static const startBecame = Template('You became {role}');
  static const startCopied = Template('You copied {copied} and became {role}');
  static const startBrief = Template('You copied {copied}');
  static const copiedSaw = Template("{start}, then saw {name}'s card.");
  static const copiedCenter = Template('{start}, then saw 2 center cards.');
  static const copiedTook = Template(
    "{start}, then took {name}'s card and became {taken}.",
  );
  static const copiedSwapped = Template('{start}, then swapped {a} and {b}.');
  static const copiedDrunk = Template('{start}, then took the {pos} card.');
  static const copiedMinion = Template('{start}, then saw the Werewolves.');
  static const copiedMinionOne = Template('{start}, then saw the Werewolf.');
  static const copiedNone = Template(
    '{start}; no player started as a Werewolf.',
  );
  static const copiedNothing = Template('{start}, then did nothing.');

  /// One of a role that more than one may hold: "a Seer", "an Insomniac".
  static const one = Template('a {role}');
  static const oneVowel = Template('an {role}');

  /// The one card of a role that no set holds twice: "the Seer".
  static const only = Template('the {role}');

  /// A screen reader's picture: each card, by who held it.
  static const cardUp = Template('{who}: {role}.');
  static const cardDown = Template('{who}: face down.');
}
