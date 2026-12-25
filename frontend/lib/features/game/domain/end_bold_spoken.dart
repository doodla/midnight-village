import '../../../design_system/copy/copy.dart';
import '../../../design_system/models/role.dart';
import 'end_bold_result.dart';
import 'game_outcome.dart';
import 'outcome_view.dart';

/// What a screen reader says for [friend]'s card on the painted board, in the
/// words of today's board (`spokenCard`): the name, the role and the dealt one,
/// won or hanged, the mark, and who voted for them, which the arrows show.
String spokenBold(BoldResult result, int friend, EndMarks marks) {
  final s = result.seats[friend];
  final id = s.seat.id;
  final name = s.seat.name;
  final hunter = result.shots.entries
      .where((shot) => shot.value == friend)
      .map((shot) => result.seats[shot.key].seat.name)
      .firstOrNull;
  return [
    if (friend == result.viewer)
      EndCopy.cardYou.fill({'name': name})
    else if (hunter != null)
      EndCopy.cardPicked.fill({'name': name, 'hunter': hunter})
    else
      EndCopy.cardName.fill({'name': name}),
    if (s.moved)
      EndCopy.wasRole.fill({
        'now': s.now.displayName,
        'dealt': s.dealt.displayName,
      })
    else
      EndCopy.cardRole.fill({'role': s.now.displayName}),
    if (s.died) EndCopy.hangedWord else if (s.won) EndCopy.wonWord,
    if (marks.gone(id))
      EndCopy.leftWord
    else if (marks.marked(id))
      EndCopy.againWord,
    ?_votes(result, (v) => v.votedFor == id),
  ].join(' ');
}

/// The votes for no one; null where there are none.
String? spokenNoOne(BoldResult result) => switch (_votes(
  result,
  (v) => v.votedNoOne,
)) {
  final votes? => '${EndCopy.cardName.fill({'name': VoteCopy.noOne})} $votes',
  _ => null,
};

String spokenCentre(BoldResult result) => EndCopy.middle.fill({
  'roles': result.centre.map((r) => r.displayName).join(EndCopy.listComma),
});

String? _votes(BoldResult result, bool Function(EndSeat voter) voted) {
  final voters = [
    for (final s in result.seats)
      if (voted(s)) s,
  ]..sort((a, b) => a.seat.seat.compareTo(b.seat.seat));
  return voters.isEmpty
      ? null
      : EndCopy.votes.fill({
          'names': voters.map((s) => s.seat.name).join(EndCopy.listComma),
        });
}
