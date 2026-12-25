import 'package:flutter/foundation.dart';

import '../models/role.dart';
import 'copy.dart';

/// One case of a win: [then], after [when] where the win hangs on whether a
/// player is a Werewolf ([werewolves]; null: one case, always true).
typedef WinCase = ({String? when, String then, bool? werewolves});

/// How a player wins at the talk, by the last card they know they have: a
/// [heading], its [cases], and [since]: whether the card may have moved after
/// that (`RoleText.since`). From the role text's own lines
/// (`RoleCopy`), so the card and this never say two things.
@immutable
class WinText {
  const WinText._(this.heading, this.cases, this.since);

  /// A player who holds [role]'s card, in a game with the roles [inGame] (the
  /// whole deck, never who holds what). A night role taken or seen at the end
  /// has no turn left: it wins as its team.
  factory WinText.holding(
    RoleId role, {
    required Set<RoleId> inGame,
    required String since,
  }) {
    WinText one(String heading, String then) =>
        WinText._(heading, [(when: null, then: then, werewolves: null)], since);
    return switch (role) {
      RoleId.minion =>
        WinText._(RoleCopy.minionHeading.fill({'role': role.displayName}), [
          (
            when: RoleCopy.minionIfWerewolf,
            then: RoleCopy.minionThenSpared.among(inGame),
            werewolves: true,
          ),
          (
            when: RoleCopy.minionIfNone,
            then:
                (inGame.contains(RoleId.doppelganger)
                        ? RoleCopy.minionThenOtherOrCopy
                        : RoleCopy.minionThenOther)
                    .among(inGame),
            werewolves: false,
          ),
        ], since),
      RoleId.werewolf => one(
        RoleCopy.winsIf,
        RoleCopy.werewolfWins.among(inGame),
      ),
      RoleId.tanner => one(RoleCopy.winsIf, RoleCopy.tannerWins),
      RoleId.doppelganger => one(RoleCopy.wins, RoleCopy.doppelgangerCardWins),
      _ => one(RoleCopy.winsIf, RoleCopy.villageWins),
    };
  }

  /// A player who took a card from the center unseen (the Drunk).
  factory WinText.unseen({
    required Set<RoleId> inGame,
    required String since,
  }) => WinText._(RoleCopy.wins, [
    (when: null, then: RoleCopy.drunkWins.among(inGame), werewolves: null),
  ], since);

  final String heading;
  final List<WinCase> cases;
  final String since;

  /// Another player may have swapped the card.
  bool get mayHaveMoved => since == RoleCopy.askAround;

  /// Every word, in reading order.
  List<String> get lines => [
    heading,
    for (final c in cases) ...[?c.when, c.then],
    since,
  ];

  @override
  bool operator ==(Object other) =>
      other is WinText && listEquals(other.lines, lines);

  @override
  int get hashCode => Object.hashAll(lines);
}
