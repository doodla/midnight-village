import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/models/game_result.dart';
import '../../../../design_system/models/role.dart';
import '../../domain/end_banner.dart';
import '../../domain/game_outcome.dart';
import '../../domain/night_timeline.dart';
import '../../domain/outcome_view.dart';

// A trial's two endings, judged from the results alone: a village with no
// Werewolf among its players, and the Seer who was right.

/// No player holds a Werewolf at the end (a Doppelganger who copied one
/// does). A Doppelganger whose copy the results do not tell: not said.
bool noWerewolfIn(GameOutcome outcome) => endSeatsOf(outcome).every(
  (s) =>
      s.plays != RoleId.werewolf &&
      (s.now != RoleId.doppelganger || s.copied != null),
);

/// The banner of a village with no Werewolf: the ordinary words for who was
/// hanged, who won by the server's winning players (never the teams: the
/// village can win with nobody of it at the table), and that there is none.
EndBanner noWerewolfBannerOf(GameOutcome outcome, int viewerId) {
  final seats = endSeatsOf(outcome);
  final deaths = deathsOf(seats);
  final you = seats.where((s) => s.seat.id == viewerId).firstOrNull;
  final teams = {
    for (final s in seats)
      if (s.won) s.team,
  };
  final (who, short) = _whoWon(seats, you, teams);
  const none = EndCopy.noWerewolf;
  final forms = deaths.nobody
      ? {'$none $who', '$none $short'}
      : {
          for (final first in [hangedWords(deaths), hangedCount(deaths)])
            for (final second in [who, short]) '$first $second $none',
        };
  return EndBanner(
    forms: forms.toList(),
    red:
        teams.contains(TeamId.werewolf) ||
        (teams.contains(TeamId.independent) && !teams.contains(TeamId.village)),
  );
}

(String, String) _whoWon(List<EndSeat> seats, EndSeat? you, Set<TeamId> teams) {
  if (teams.isEmpty) return (EndCopy.nobodyWins, EndCopy.nobodyWins);
  if (you != null && you.won) {
    final alone = seats.where((s) => s.won).length == 1;
    return (
      you.team == TeamId.village
          ? EndCopy.youWinVillage
          : alone
          ? EndCopy.youWinAlone
          : EndCopy.youWinShort,
      EndCopy.youWinShort,
    );
  }
  return (
    teams.contains(TeamId.village)
        ? EndCopy.youLoseVillage
        : !teams.contains(TeamId.werewolf)
        ? EndCopy.youLoseTanner
        : teams.contains(TeamId.independent)
        ? EndCopy.tannerAndMinionWin
        : EndCopy.minionWins,
    EndCopy.youLoseShort,
  );
}

/// Who saw whose Werewolf.
typedef TrySaw = ({EndSeat seer, EndSeat seen});

/// A Seer (or a Doppelganger who copied one) was told "Werewolf" of a
/// player's card, that player holds that same card at the end, and the
/// Werewolves win. Not one who ends on the Werewolves' side, nor a practice
/// player. Of two: the hanged one, else the Seer. Null: nothing to say.
TrySaw? sawWerewolfIn(GameOutcome outcome) {
  final night = outcome.timeline;
  if (night == null) return null;
  if (!outcome.result.winningTeams.contains(TeamId.werewolf)) return null;
  final seats = {for (final s in endSeatsOf(outcome)) s.seat.id: s};
  final found = <({TrySaw saw, int rank})>[];
  for (final step in night.steps) {
    if (step.action != TimelineAction.peekPlayer || step.role != RoleId.seer) {
      continue;
    }
    for (final look in step.lookedAt) {
      final place = look.place;
      if (place is! PlayerPlace ||
          night.cards[look.cardId]?.role != RoleId.werewolf ||
          night.finalPositions.players[place.playerId] != look.cardId) {
        continue;
      }
      final seen = seats[place.playerId];
      for (final id in step.actors) {
        final seer = seats[id];
        if (seer == null ||
            seen == null ||
            seer.plays == RoleId.werewolf ||
            seer.plays == RoleId.minion ||
            outcome.practice.contains(id)) {
          continue;
        }
        final hanged = seer.diedBy == EliminationReason.vote;
        found.add((
          saw: (seer: seer, seen: seen),
          rank:
              (hanged ? 0 : 2) + (step.doppelgangerActors.contains(id) ? 1 : 0),
        ));
      }
    }
  }
  if (found.isEmpty) return null;
  return found.reduce((a, b) => b.rank < a.rank ? b : a).saw;
}
