import 'package:flutter/foundation.dart';

import '../models/role.dart';
import 'copy.dart';

/// One step of a role's text: its [label] ("Tonight", "You win if"; null: the
/// lines stand alone) and its [lines], one per case.
@immutable
class RolePart {
  const RolePart(this.label, this.lines);

  final String? label;
  final List<String> lines;
}

/// One role's text: what the 04 face, "You" at night and the role sheet (03b)
/// say about it, a step each: [night], the Hunter's [vote], [wins] and
/// [morning] (first-time play spec, section 3, "Role text"; drawn by
/// `RoleSteps`).
@immutable
class RoleText {
  const RoleText._(
    this.role, {
    required this.night,
    required this.wins,
    required this.morning,
    this.inGame,
    this.vote,
    this.taken = false,
    this.became = false,
  });

  /// The text for [role]: the one table every screen reads. [inGame]: the
  /// roles in tonight's set, the whole deck every player sees, dealt or in the
  /// center, never who was dealt what; a role that is not in it is not named.
  /// Null where there is no game to go by: the whole text.
  factory RoleText.of(RoleId role, {Set<RoleId>? inGame}) => RoleText._(
    role,
    inGame: inGame,
    night: RolePart(RoleCopy.tonight, _night(role)),
    vote: role == RoleId.hunter
        ? const RolePart(RoleCopy.vote, [RoleCopy.hunterVote])
        : null,
    wins: _wins(role, inGame),
    morning: RolePart(RoleCopy.morning, [
      switch (role) {
        RoleId.drunk => RoleCopy.drunkMorning,
        RoleId.insomniac => RoleCopy.insomniacMorning,
        RoleId.robber =>
          maySwap(role, inGame)
              ? RoleCopy.robberMorning
              : RoleCopy.robberMorningUnswapped,
        _ when !maySwap(role, inGame) => RoleCopy.nobodySwaps,
        RoleId.doppelganger => RoleCopy.doppelgangerMorning.among(inGame),
        _ => RoleCopy.maySwap,
      },
    ]),
  );

  /// [RoleText.of] where no night is being played (03b).
  factory RoleText.sheet(RoleId role, {Set<RoleId>? inGame}) =>
      RoleText.of(role, inGame: inGame)._nightAs(
        RolePart(
          RoleCopy.atNight,
          role == RoleId.doppelganger
              ? const [RoleCopy.doppelgangerAtNight]
              : _night(role),
        ),
      );

  /// [RoleText.of] on the card a Doppelganger has become: the Drunk's and the
  /// Insomniac's mornings are her own, every other word the dealt role's.
  factory RoleText.copied(RoleId role, {Set<RoleId>? inGame}) {
    final text = RoleText.of(role, inGame: inGame);
    final morning = switch (role) {
      RoleId.drunk =>
        maySwapAfter(by: role, copy: true, inGame: inGame)
            ? RoleCopy.copiedDrunkMorning
            : RoleCopy.copiedDrunkMorningUnswapped,
      RoleId.insomniac => RoleCopy.copiedInsomniacMorning,
      _ => null,
    };
    return RoleText._(
      role,
      became: true,
      inGame: inGame,
      night: text.night,
      vote: text.vote,
      wins: text.wins,
      morning: morning == null
          ? text.morning
          : RolePart(text.morning.label, [morning]),
    );
  }

  /// The text of a card taken or found tonight by [by], the role that did it:
  /// [role] with its turn over, so a night role wins as its team. Whether it
  /// may move again goes by [by]'s own turn ([maySwapAfter]); [took] is false
  /// for a Robber who kept his own.
  factory RoleText.taken(
    RoleId role, {
    required RoleId by,
    bool copy = false,
    bool took = true,
    Set<RoleId>? inGame,
  }) {
    final text = RoleText.of(role, inGame: inGame);
    return RoleText._(
      role,
      became: copy,
      inGame: inGame,
      night: text.night,
      vote: text.vote,
      wins: switch (role) {
        RoleId.robber || RoleId.drunk => _wins(RoleId.villager, inGame),
        RoleId.doppelganger => const RolePart(RoleCopy.wins, [
          RoleCopy.doppelgangerCardWins,
        ]),
        _ => text.wins,
      },
      morning: RolePart(text.morning.label, [
        if (by == RoleId.insomniac)
          RoleCopy.insomniacMorning
        else
          maySwapAfter(by: by, copy: copy, took: took, inGame: inGame)
              ? RoleCopy.maySwap
              : RoleCopy.nobodySwaps,
      ]),
      taken: true,
    );
  }

  /// The same with [lines] under "Tonight": what this night has already told.
  RoleText tonight(List<String> lines) =>
      _nightAs(RolePart(night.label, lines));

  /// The same once the night is over: "Last night" and what a role that was
  /// told nothing did then, after how it wins; and, for the morning, [since]:
  /// whether the card may have moved after its turn ([RoleText.since]).
  RoleText after(String since) => RoleText._(
    role,
    became: became,
    inGame: inGame,
    night: RolePart(
      RoleCopy.lastNight,
      sleeps
          ? const [NightCopy.slept, RoleCopy.sawNothing]
          : const [SawCopy.didNothing],
    ),
    vote: vote,
    wins: wins,
    morning: RolePart(null, [since]),
    taken: taken,
  );

  /// The same once the night has answered the question in its words ("Alone?",
  /// "None?"): the [answer], and of those words only what follows the
  /// question. A role that is asked nothing there has the answer alone.
  RoleText answered(String answer) {
    final words = night.lines.single;
    final asked = words.indexOf(_question);
    return tonight([
      answer,
      if (asked >= 0) words.substring(asked + _question.length),
    ]);
  }

  static const _question = '? ';

  RoleText _nightAs(RolePart night) => RoleText._(
    role,
    became: became,
    inGame: inGame,
    night: night,
    vote: vote,
    wins: wins,
    morning: morning,
    taken: taken,
  );

  static List<String> _night(RoleId role) => switch (role) {
    RoleId.werewolf => const [RoleCopy.werewolfNight],
    RoleId.minion => const [RoleCopy.minionNight],
    RoleId.mason => const [RoleCopy.masonNight],
    RoleId.seer => const [RoleCopy.seerNight],
    RoleId.robber => const [RoleCopy.robberNight],
    RoleId.troublemaker => const [RoleCopy.troublemakerNight],
    RoleId.drunk => const [RoleCopy.drunkNight],
    RoleId.insomniac => const [RoleCopy.insomniacNight],
    RoleId.doppelganger => const [RoleCopy.doppelgangerNight],
    RoleId.hunter ||
    RoleId.villager ||
    RoleId.tanner => const [RoleCopy.sleep, RoleCopy.seeNothing],
  };

  /// Whether another card in the set can swap this one: a Robber's or a
  /// Troublemaker's, and for those two cards a Doppelganger's who copies them.
  /// Without either in the set she has nobody to copy a swap of others from.
  static bool maySwap(RoleId role, Set<RoleId>? inGame) {
    if (inGame == null) return true;
    const swappers = {RoleId.robber, RoleId.troublemaker};
    return inGame.intersection(swappers).difference({role}).isNotEmpty ||
        (swappers.contains(role) && inGame.contains(RoleId.doppelganger));
  }

  /// Whether another player can still swap the card of one whose turn as [by]
  /// is over: his own role, or the one a Doppelganger copied ([copy]). The
  /// Insomniac looks last. A Doppelganger acts before every other. Nobody
  /// moves the Drunk's card after his turn, and only a Troublemaker that of a
  /// Robber who [took] one.
  static bool maySwapAfter({
    required RoleId by,
    bool copy = false,
    bool took = false,
    Set<RoleId>? inGame,
  }) => switch (by) {
    RoleId.insomniac => false,
    _ when copy => maySwap(RoleId.doppelganger, inGame),
    RoleId.drunk => false,
    RoleId.robber when took =>
      inGame == null || inGame.contains(RoleId.troublemaker),
    _ => maySwap(by, inGame),
  };

  /// What My night, and the card after the night, say of the card since that
  /// turn, by [maySwapAfter]: to ask around, or why there is no need to. Of a
  /// Robber's card only that nobody moved it after him: one he kept he could
  /// have swapped himself, and one he took a Doppelganger who copied the Robber
  /// may have moved before.
  static String since({
    required RoleId by,
    bool copy = false,
    bool took = false,
    Set<RoleId>? inGame,
  }) => maySwapAfter(by: by, copy: copy, took: took, inGame: inGame)
      ? RoleCopy.askAround
      : switch (by) {
          RoleId.insomniac => RoleCopy.lookedLast,
          RoleId.drunk || RoleId.robber => RoleCopy.nobodyAfter,
          _ => RoleCopy.nobodySwapped,
        };

  /// Whether a card in the set is on the Werewolf team.
  static bool _mayBeWerewolf(Set<RoleId>? inGame) =>
      inGame == null ||
      inGame.contains(RoleId.werewolf) ||
      inGame.contains(RoleId.minion);

  static RolePart _wins(RoleId role, Set<RoleId>? inGame) => switch (role) {
    RoleId.werewolf => RolePart(RoleCopy.winsIf, [
      RoleCopy.werewolfWins.among(inGame),
    ]),
    RoleId.tanner => const RolePart(RoleCopy.winsIf, [RoleCopy.tannerWins]),
    RoleId.minion => RolePart(RoleCopy.wins, [
      RoleCopy.minionWins.among(inGame),
      (inGame == null || inGame.contains(RoleId.doppelganger)
              ? RoleCopy.minionNoWerewolfOrCopy
              : RoleCopy.minionNoWerewolf)
          .among(inGame),
    ]),
    RoleId.robber => RolePart(RoleCopy.wins, [
      (_mayBeWerewolf(inGame)
              ? RoleCopy.robberWins
              : RoleCopy.robberWinsNoWerewolf)
          .among(inGame),
    ]),
    RoleId.drunk => RolePart(RoleCopy.wins, [
      (_mayBeWerewolf(inGame)
              ? RoleCopy.drunkWins
              : RoleCopy.drunkWinsNoWerewolf)
          .among(inGame),
    ]),
    RoleId.doppelganger => const RolePart(RoleCopy.wins, [
      RoleCopy.doppelgangerWins,
    ]),
    _ => const RolePart(RoleCopy.winsIf, [RoleCopy.villageWins]),
  };

  final RoleId role;

  /// The set the text was made for; null: none known.
  final Set<RoleId>? inGame;

  /// Whether a Doppelganger holds it ([RoleText.copied], or taken by one).
  final bool became;

  /// "Tonight" ("At night" on the sheet, "Last night" once it is over).
  final RolePart night;

  /// "If the vote kills you": the Hunter's alone.
  final RolePart? vote;

  /// "You win if", or "You win".
  final RolePart wins;

  /// "By morning"; once the night is over, a line with no label.
  final RolePart morning;

  /// The night is over ([after]).
  bool get past => night.label == RoleCopy.lastNight;

  /// Whether the card was taken or found tonight ([RoleText.taken]).
  final bool taken;

  /// The steps, in reading order.
  List<RolePart> get parts =>
      past ? [?vote, wins, night, morning] : [night, ?vote, wins, morning];

  /// "a Seer", "an Insomniac": more than one player may be it.
  static String one(RoleId role) =>
      (role == RoleId.insomniac ? NightStoryCopy.oneVowel : NightStoryCopy.one)
          .fill({'role': role.displayName});

  /// What a player whose phone showed them the new card [role] is told of its
  /// turn: that it is not theirs. Null where the role has none, and where
  /// theirs was that role's turn ([by]: dealt, or copied). [past]: the night is
  /// over.
  static String? unplayed(
    RoleId role, {
    required RoleId by,
    required bool past,
  }) => role == by || RoleText.of(role).sleeps
      ? null
      : past
      ? NightStoryCopy.wasUnplayed
      : NightStoryCopy.unplayed;

  /// The role a player's new card is: "the Seer", but "a Werewolf", since a
  /// set may hold more than one Werewolf, Mason or Villager.
  static String theOne(RoleId role) => switch (role) {
    RoleId.werewolf || RoleId.mason || RoleId.villager => one(role),
    _ => NightStoryCopy.only.fill({'role': role.displayName}),
  };

  /// A role with nothing to do at night: its card says so large, under a moon.
  bool get sleeps => night.lines.firstOrNull == RoleCopy.sleep;

  /// The role's tag: its team, as the card in hand would play it, never the
  /// role's own name.
  String get tag => switch (role) {
    RoleId.doppelganger => RoleCopy.copies,
    _ => teamLabel(team),
  };

  /// The team the role's tag is coloured for, the same on every surface
  /// (`TagChip.team`): the Werewolf team's red, the Village's blue; the Tanner
  /// is on neither, and the Doppelganger not yet.
  TeamId get team => switch (role) {
    RoleId.werewolf || RoleId.minion => TeamId.werewolf,
    RoleId.tanner || RoleId.doppelganger => TeamId.independent,
    _ => TeamId.village,
  };

  /// Every word on the card, in reading order: the tag, then each step's
  /// label and lines.
  List<String> get lines => [
    tag,
    for (final part in parts) ...[?part.label, ...part.lines],
  ];

  /// A team's tag on the end board, from the server's `team`.
  static String teamTag(TeamId team) => switch (team) {
    TeamId.village => RoleCopy.village,
    TeamId.werewolf => RoleId.werewolf.displayName,
    TeamId.independent => RoleCopy.alone,
  };

  /// A team's tag beside a role's name (a card, a sheet, the count): never
  /// the name twice, so the Werewolf team's reads "Werewolf team".
  static String teamLabel(TeamId team) => switch (team) {
    TeamId.werewolf => RoleCopy.werewolfTeam.fill({
      'role': teamTag(TeamId.werewolf),
    }),
    _ => teamTag(team),
  };
}
