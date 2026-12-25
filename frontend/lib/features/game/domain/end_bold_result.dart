import '../../../design_system/copy/copy.dart';
import '../../../design_system/models/game_result.dart';
import '../../../design_system/models/role.dart';
import 'end_banner.dart';
import 'end_bold_votes.dart' show BoldVote;
import 'game_outcome.dart';
import 'outcome_view.dart';

/// The banner's paper on the painted board.
enum BoldPaper { village, red, plain }

/// The banner's words: who died, and on a line of its own who won.
class BoldSaying {
  BoldSaying(
    List<String> died,
    this.won, {
    required this.lines,
    this.wide = false,
  }) : died = died.join(' ');

  final String died;
  final String won;

  /// The most lines it may take before a shorter one is better.
  final int lines;

  /// Only for a phone with room: on a small one the count reads better.
  final bool wide;

  @override
  String toString() => '$died $won';
}

/// The end of a game as the painted board shows it. Everything is by a friend's
/// place on the board: the others in seat order, the viewer last.
class BoldResult {
  factory BoldResult(GameOutcome outcome, int viewerId) {
    final inOrder = endSeatsOf(outcome);
    final seats = [
      for (final s in inOrder)
        if (s.seat.id != viewerId) s,
      for (final s in inOrder)
        if (s.seat.id == viewerId) s,
    ];
    final at = {for (final (i, s) in seats.indexed) s.seat.id: i};
    final hanged = {
      for (final (i, s) in seats.indexed)
        if (s.diedBy == EliminationReason.vote) i,
    };
    final shots = {
      for (final i in hanged)
        if (_isHunter(seats[i]))
          if (at[seats[i].votedFor] case final target?)
            if (seats[target].diedBy == EliminationReason.hunterChain)
              i: target,
    };
    return BoldResult._(
      seats: seats,
      viewer: at[viewerId],
      centre: outcome.result.centerCards,
      hanged: hanged,
      shots: shots,
      votes: [
        for (final s in seats)
          if (at[s.votedFor] case final target?)
            BoldVote.seat(target)
          else if (s.votedNoOne)
            const BoldVote.noOne()
          else
            null,
      ],
      paper: switch (endIsRed(outcome)) {
        null => BoldPaper.plain,
        true => BoldPaper.red,
        false => BoldPaper.village,
      },
      sayings: _sayingsOf(inOrder, {
        for (final MapEntry(:key, :value) in shots.entries)
          seats[key].seat.id: seats[value],
      }, wonLineOf(outcome, viewerId)),
    );
  }

  const BoldResult._({
    required this.seats,
    required this.viewer,
    required this.centre,
    required this.hanged,
    required this.shots,
    required this.votes,
    required this.paper,
    required this.sayings,
  });

  final List<EndSeat> seats;

  /// Null: the viewer did not play.
  final int? viewer;

  /// The cards Left, Middle and Right at the end.
  final List<RoleId> centre;
  final Set<int> hanged;

  /// Each hanged Hunter who shot, and whom.
  final Map<int, int> shots;

  /// Null: gave no vote.
  final List<BoldVote?> votes;
  final BoldPaper paper;

  /// What the banner may say, the best first: names before the reason, and a
  /// count last.
  final List<BoldSaying> sayings;

  bool wasShot(int i) => seats[i].diedBy == EliminationReason.hunterChain;
}

/// Without the night's record nobody knows whom a Doppelganger copied; one who
/// voted for a friend that was shot was a Hunter.
bool _isHunter(EndSeat s) =>
    s.plays == RoleId.hunter ||
    s.now == RoleId.doppelganger && s.copied == null;

/// Longer lists of names than this are a count.
const _mostNamed = 3;

/// The one place that chooses the banner's sentences.
List<BoldSaying> _sayingsOf(
  List<EndSeat> seats,
  Map<int, EndSeat> shots,
  ({String whole, String short}) won,
) {
  final deaths = deathsOf(seats);
  final hanged = deaths.voted;
  if (deaths.nobody) {
    return [
      BoldSaying([EndCopy.nobodyDied], won.whole, lines: 2),
      BoldSaying([EndCopy.nobodyDied], won.short, lines: 4),
    ];
  }
  final names = [for (final s in hanged) s.seat.name];
  final listed = joinNames(names);
  final shot = _shotOf(hanged, shots);
  final count = hanged.isEmpty ? '' : EndCopy.count(hanged.length);
  final named = names.length <= _mostNamed;
  final wide = {for (final s in shots.values) s.seat.id}.length > 1;
  final counted = names.length > 1 ? EndCopy.wereHanged.fillIn([count]) : null;

  return [
    for (final won in {won.whole, won.short}) ...[
      if (named && _byTie(seats, hanged))
        BoldSaying(
          [
            EndCopy.tieHangs.fillIn([listed]),
            ...shot,
          ],
          won,
          lines: 3,
          wide: wide,
        ),
      if (names.length == 1 && shot.isNotEmpty)
        BoldSaying(
          [
            EndCopy.hangedAndShot.fillIn([
              listed,
              deaths.chosen.first.seat.name,
            ]),
          ],
          won,
          lines: 4,
        )
      else if (names.length == 1)
        BoldSaying(
          [
            EndCopy.wasHanged.fillIn([listed]),
          ],
          won,
          lines: 4,
        )
      else if (named)
        BoldSaying(
          [
            EndCopy.wereHanged.fillIn([listed]),
            ...shot,
          ],
          won,
          lines: names.length == 2 ? 4 : 3,
          wide: wide,
        ),
      if (counted != null)
        BoldSaying([counted, ...shot], won, lines: 3, wide: wide),
      if (shot.isNotEmpty)
        BoldSaying(
          [
            (names.length == 1
                    ? EndCopy.oneHangedAndCount
                    : EndCopy.hangedAndCount)
                .fillIn([
                  count,
                  EndCopy.count(deaths.chosen.length).toLowerCase(),
                ]),
          ],
          won,
          lines: 4,
        ),
    ],
  ];
}

/// "Gus shot Ida.", "Ann and Ben shot Cat.", "Ann shot Cat and Ben shot Dan."
List<String> _shotOf(List<EndSeat> hanged, Map<int, EndSeat> shots) {
  final by = <int, List<String>>{};
  final named = <int, String>{};
  for (final s in hanged) {
    final target = shots[s.seat.id];
    if (target == null) continue;
    (by[target.seat.id] ??= []).add(s.seat.name);
    named[target.seat.id] = target.seat.name;
  }
  final each = [
    for (final MapEntry(:key, :value) in by.entries)
      (hunter: joinNames(value), shot: named[key]!),
  ];
  return switch (each) {
    [] => const [],
    [final one] => [
      EndCopy.shot.fillIn([one.hunter, one.shot]),
    ],
    _ => [
      EndCopy.shotEach.fillIn([
        for (final e in each) EndCopy.shotOne.fillIn([e.hunter, e.shot]),
      ]),
    ],
  };
}

/// No one had as many votes as each of the [hanged]: a tie with No one hangs.
bool _byTie(List<EndSeat> seats, List<EndSeat> hanged) {
  if (hanged.isEmpty) return false;
  final none = seats.where((s) => s.votedNoOne).length;
  final most = seats.where((s) => s.votedFor == hanged.first.seat.id).length;
  return none > 0 && none == most;
}
