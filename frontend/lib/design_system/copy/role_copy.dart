part of 'copy.dart';

/// The role text (single source for the 04 face, "You" at night and 03b): a
/// tag, then what the role does tonight, how it wins, and what is true of its
/// card by morning. Whole sentences: the 8 words a sentence hold for every
/// line but these (operator, 24 December 2026). A line that names a role which
/// may not be in the game says so in itself ([RoleLine]).
abstract final class RoleCopy {
  // The headings, one over each step of the card.
  static const tonight = Words._('Tonight');

  /// [tonight] where no night is being played (03b).
  static const atNight = Words._('At night');

  /// [tonight] once the night is over.
  static const lastNight = Words._('Last night');
  static const vote = Words._('If the vote kills you');

  /// Over a win that is a condition ("A Werewolf dies."), and over one that
  /// says as whom or when ("As your new card wins.").
  static const winsIf = Words._('You win if');
  static const wins = Words._('You win');
  static const morning = Words._('By morning');

  /// On a small card that is any player's.
  static const player = Words._('Player');

  // Tags. Never a role's own name again (owner's rule, 24 November 2026):
  // the Werewolf team's is [werewolfTeam].
  static const village = Words._('Village');
  static const alone = Words._('Alone');
  static const copies = Words._('Copies');

  /// The Werewolf team's tag beside the role's name, so it does not read as
  /// the name twice.
  static const werewolfTeam = Template('{role} team');

  static const werewolfNight = Words._(
    'See who the other Werewolves are. Alone? '
    'You may look at 1 of the 3 cards in the center.',
  );
  static const minionNight = Words._(
    "See who the Werewolves are. They don't see you.",
  );
  static const masonNight = Words._(
    'See who the other Masons are. None? '
    "The other card went to the center. You don't look.",
  );
  static const seerNight = Words._(
    "You may look at 1 player's card, or 2 of the 3 cards in the center.",
  );
  static const robberNight = Words._(
    'You may swap cards with a player. Then you see your new card.',
  );
  static const troublemakerNight = Words._(
    "You may swap the cards of 2 other players. You don't see them.",
  );
  static const drunkNight = Words._(
    'Swap your card with 1 of the 3 cards in the center. '
    "You don't see your new card.",
  );
  static const insomniacNight = Words._(
    'You wake last and look at your own card. Has it been swapped?',
  );
  static const doppelgangerNight = Words._(
    "Look at 1 player's card. "
    'You become that role and do tonight what it does.',
  );

  /// The same on the sheet, where no night is being played.
  static const doppelgangerAtNight = Words._(
    "Look at 1 player's card. You become that role and do what it does.",
  );
  static const sleep = Words._('You sleep.');
  static const seeNothing = Words._('You see nothing.');

  // Tonight, once the server has said who the partners are: they stand beside
  // the words, so the words say only what they are.
  static const otherWerewolves = Words._('The other Werewolves.');
  static const otherWerewolf = Words._('The other Werewolf.');
  static const otherMasons = Words._('The other Masons.');
  static const otherMason = Words._('The other Mason.');
  static const minionUnseen = Words._("They don't see you.");

  // Last night, the same once it is over.
  static const sawNothing = Words._('You saw nothing.');
  static const minionWasUnseen = Words._("They didn't see you.");
  static const otherMasonCenter = Words._(
    'The other Mason card was in the center.',
  );

  static const hunterVote = Words._('The player you voted for dies too.');

  static const villageWins = Words._(
    'A Werewolf dies. Or nobody dies, if no player is a Werewolf.',
  );
  static const werewolfWins = RoleLine(
    'No Werewolf dies[tanner:, and no Tanner dies].',
  );
  static const minionWins = RoleLine(
    'If a player is a Werewolf: when no Werewolf[tanner: and no Tanner] dies. '
    "Your own death doesn't matter.",
  );
  static const minionNoWerewolf = RoleLine(
    'If no player is a Werewolf: when someone else dies.'
    "[tanner: The Tanner doesn't count.]",
  );

  /// The same in a set with a Doppelganger: one who copied the Minion is a
  /// Minion too, and her death does not count either; one who copied the Tanner
  /// is a Tanner too.
  static const minionNoWerewolfOrCopy = RoleLine(
    'If no player is a Werewolf: when someone other than a Minion'
    '[tanner: or a Tanner] dies.',
  );
  static const robberWins = RoleLine(
    'As the card you end with wins. '
    'It may be Village[tanner:, Werewolf or Tanner| or Werewolf].',
  );
  static const drunkWins = RoleLine(
    'As your new card wins. '
    'It may be Village[tanner:, Werewolf or Tanner| or Werewolf].',
  );
  // With neither a Werewolf nor a Minion in the set.
  static const robberWinsNoWerewolf = RoleLine(
    'As the card you end with wins.[tanner: It may be Village or Tanner.]',
  );
  static const drunkWinsNoWerewolf = RoleLine(
    'As your new card wins.[tanner: It may be Village or Tanner.]',
  );
  static const doppelgangerWins = Words._(
    'As that role wins. Your phone shows you its card, with all it does.',
  );
  static const tannerWins = Words._(
    'You die. So get the others to vote for you.',
  );

  // How you win now, at the talk (My night): the card you know you have. The
  // Minion's two cases are a row each under one heading.
  static const minionHeading = Template('As the {role}, you win');
  static const minionIfWerewolf = Words._('If a player is a Werewolf:');
  static const minionThenSpared = RoleLine(
    'no Werewolf[tanner: or Tanner] dies. You may die.',
  );
  static const minionIfNone = Words._('If no player is:');
  static const minionThenOther = RoleLine(
    'someone other than you[tanner: or the Tanner| (a Minion)] dies.',
  );

  /// [minionThenOther] in a set with a Doppelganger.
  static const minionThenOtherOrCopy = RoleLine(
    'someone other than a Minion[tanner: or a Tanner] dies.',
  );

  /// Her card in another's hand: it plays as whatever she copied.
  static const doppelgangerCardWins = Words._(
    "As the role the Doppelganger copied. Your phone won't say which.",
  );

  /// Where a card may have moved after you last knew it.
  static const askAround = Words._(
    "Your phone won't say if your card was swapped. Ask around. "
    'The new one counts.',
  );

  // Where it cannot have, in its place.
  static const lookedLast = Words._("It can't change now.");
  static const nobodyAfter = Words._('Nobody swapped it after you.');
  static const nobodySwapped = Words._('No other player could swap your card.');

  static const maySwap = Words._(
    'Someone may swap your card. '
    'Then you are your new card, and win as it does. Nobody tells you.',
  );
  static const doppelgangerMorning = RoleLine(
    'Someone may swap your card. '
    'Then you are your new card, and win as it does. '
    'Nobody tells you[insomniac:, unless you copied the Insomniac].',
  );
  static const robberMorning = Words._(
    'You are the card you took, if you took one. '
    'Someone may swap your card. Then you are that new card. '
    'Nobody tells you.',
  );
  static const drunkMorning = Words._(
    'You are the card from the center, not the Drunk. '
    'Nobody swaps it after you. Nobody tells you which card it is.',
  );

  // The same mornings in a set where no other card can swap this one.
  static const nobodySwaps = Words._('No other player can swap your card.');
  static const robberMorningUnswapped = Words._(
    'You are the card you took, if you took one. '
    'No other player can swap your card.',
  );
  static const copiedDrunkMorningUnswapped = Words._(
    'You are the card from the center, not the Drunk. '
    'No other player can swap your card. Nobody tells you which card it is.',
  );

  static const insomniacMorning = Words._(
    "You win as the card you saw. It won't change again.",
  );

  // By morning, on the card a Doppelganger has become, where the dealt role's
  // words are not true of her (rules check, 24 December 2026): a copied Drunk
  // swaps before the others do, and a copied Insomniac may see her own card.
  static const copiedDrunkMorning = Words._(
    'You are the card from the center, not the Drunk. '
    'Someone may swap your card. Then you are that new card. '
    'Nobody tells you.',
  );
  static const copiedInsomniacMorning = Words._(
    'You win as the card you saw. '
    'If it is still your own, you win as the Insomniac. '
    "It won't change again.",
  );
}
