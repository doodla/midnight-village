import '../../../design_system/copy/copy.dart';
import '../../../design_system/models/game_result.dart';
import '../../../design_system/models/role.dart';
import 'game_outcome.dart';
import 'outcome_view.dart';

// The end board's banner: two sentences, who was hanged and what it means for
// THIS player, from the results body and who "you" are (the results do not
// say). Pure Dart: the widget breaks the words into lines (`BannerSlice`),
// this only says which sentences, longest first, and which paper.
//
// Shortened by rule, never by cutting a name: the whole sentence; the second
// part short ("You win." / "You lose."); a tie's names without the tie, both
// ways; the first part as a count ("Three hanged."), the second whole; both
// short. A player's name is only ever whole
// or left out of the sentence (the tags and ribbons on the board say who).

/// What the banner says, and on which paper.
class EndBanner {
  const EndBanner({required this.forms, required this.red, this.reasons = 0});

  /// The whole sentence first, each next one shorter; never empty.
  final List<String> forms;

  /// How many of the first [forms] say that a tie hangs them.
  final int reasons;

  /// Red paper: the Werewolf team won, or the Tanner did (and the village did
  /// not). Never because this player lost.
  final bool red;

  /// The sentence a screen reader says.
  String get spoken => forms.first;

  /// [forms] for the banner's paper: the tie only where it takes no line more
  /// ([linesOf]) than the sentence without it. A line more lowers the board,
  /// and a vote in view counts for more than the reason.
  List<String> drawn(int Function(List<String> forms) linesOf) {
    if (reasons == 0) return forms;
    final plain = forms.sublist(reasons);
    final most = linesOf(plain);
    return [
      for (final form in forms.take(reasons))
        if (linesOf([form]) <= most) form,
      ...plain,
    ];
  }
}

/// The banner for the viewer [viewerId] of [outcome].
EndBanner endBannerOf(GameOutcome outcome, int viewerId) {
  final seats = endSeatsOf(outcome);
  final deaths = deathsOf(seats);
  final you = seats.where((s) => s.seat.id == viewerId).firstOrNull;
  final teams = outcome.result.winningTeams;

  final first = _hanged(deaths, tied: _tied(seats, deaths));
  final plain = _hanged(deaths, tied: false);
  final count = _count(deaths);
  final soleWinner = teams.length == 1 && seats.where((s) => s.won).length == 1;
  final second = _you(you, teams, soleWinner: soleWinner);
  final short = you == null
      ? second
      : (you.won ? EndCopy.youWinShort : EndCopy.youLoseShort);
  final forms = <String>[];
  for (final (a, b) in [
    (first, second),
    (first, short),
    (plain, second),
    (plain, short),
    (count, second),
    (count, short),
  ]) {
    final form = '$a $b';
    if (!forms.contains(form)) forms.add(form);
  }
  return EndBanner(
    forms: forms,
    red: _isRed(teams),
    reasons: first == plain ? 0 : forms.indexOf('$plain $second'),
  );
}

/// Red for the Werewolf team, and for the Tanner when the village did not
/// win too.
bool _isRed(List<TeamId> winners) =>
    winners.contains(TeamId.werewolf) ||
    (winners.contains(TeamId.independent) && !winners.contains(TeamId.village));

/// Who died, in the order they died: the vote's dead in seat order, then the
/// Hunter's pick.
class Deaths {
  const Deaths(this.voted, this.chosen);

  final List<EndSeat> voted;
  final List<EndSeat> chosen;

  bool get nobody => voted.isEmpty && chosen.isEmpty;
  List<EndSeat> get all => [...voted, ...chosen];
}

Deaths deathsOf(List<EndSeat> seats) => Deaths(
  [
    for (final s in seats)
      if (s.diedBy == EliminationReason.vote) s,
  ],
  [
    for (final s in seats)
      if (s.diedBy == EliminationReason.hunterChain) s,
  ],
);

/// The vote was a tie: two or more hang, or No one had as many votes.
bool _tied(List<EndSeat> seats, Deaths deaths) {
  if (deaths.voted.length > 1) return true;
  final hanged = deaths.voted.firstOrNull?.seat.id;
  final forNoOne = seats.where((s) => s.votedNoOne).length;
  return hanged != null &&
      forNoOne > 0 &&
      forNoOne == seats.where((s) => s.votedFor == hanged).length;
}

String _hanged(Deaths deaths, {required bool tied}) {
  if (deaths.nobody) return EndCopy.nobodyHanged;
  final names = _join([for (final s in deaths.voted) s.seat.name]);
  if (deaths.voted.isEmpty) {
    return EndCopy.hanged.fill({'names': names});
  }
  if (deaths.chosen.isEmpty) {
    return (tied ? EndCopy.tieHangs : EndCopy.hanged).fill({'names': names});
  }
  return EndCopy.hangedToo.fill({
    'names': names,
    'chosen': _join([for (final s in deaths.chosen) s.seat.name]),
  });
}

String _count(Deaths deaths) {
  final n = deaths.all.length;
  if (n == 0) return EndCopy.nobodyHanged;
  return EndCopy.hangedCount.fill({'n': n});
}

String _you(EndSeat? you, List<TeamId> winners, {required bool soleWinner}) {
  if (winners.isEmpty) return EndCopy.nobodyWins;
  if (you != null && you.won) {
    return switch (you.team) {
      TeamId.village => EndCopy.youWinVillage,
      TeamId.werewolf => EndCopy.youWinWerewolves,
      TeamId.independent =>
        soleWinner ? EndCopy.youWinAlone : EndCopy.youWinShort,
    };
  }
  return switch (winners.first) {
    TeamId.village => EndCopy.youLoseVillage,
    TeamId.werewolf => EndCopy.youLoseWerewolves,
    TeamId.independent => EndCopy.youLoseTanner,
  };
}

/// "Ana", "Ana and Ben", "Ana, Ben and Cleo".
String _join(List<String> names) => names.length < 2
    ? names.join()
    : EndCopy.andThen.fill({
        'first': names.sublist(0, names.length - 1).join(EndCopy.listComma),
        'last': names.last,
      });
