import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/domain/end_bold_result.dart';
import 'package:midnight_village/features/game/domain/end_bold_votes.dart';

import 'end_bold_cases.dart';

// Who has the rope, the hole and the sprig, every arrow's colour and the
// banner's words, for each end of the rules' own cases.

/// What each banner says first, to Eve; with the shorter ones after it.
const _said = {
  '11': ['Ann was hanged and shot Ben. You and the village win.'],
  '11b': ['Ann was hanged. You lose to the Werewolves.'],
  '11c': [
    'Ann and Ben were hanged. You and the village win.',
    'Two were hanged. You and the village win.',
  ],
  '11d': [
    'Ann was hanged and shot Ben. You lose to the Werewolves.',
    'One was hanged, one shot. You lose to the Werewolves.',
  ],
  '12': [
    'Ann and Ben were hanged. Ann shot Cat. You lose to the Werewolves.',
    'Two were hanged. Ann shot Cat. You lose to the Werewolves.',
    'Two were hanged, one shot. You lose to the Werewolves.',
  ],
  '12b': [
    'Ann and Ben were hanged. Ann shot Cat and Ben shot Dan. '
        'You and the village win.',
    'Two were hanged. Ann shot Cat and Ben shot Dan. You and the village win.',
    'Two were hanged, two shot. You and the village win.',
  ],
  '12c': [
    'Ann, Ben and Cat were hanged. Ann shot Gus. You lose to the Werewolves.',
    'Three were hanged. Ann shot Gus. You lose to the Werewolves.',
    'Three were hanged, one shot. You lose to the Werewolves.',
  ],
  '13': ['Ann was hanged. You and the village win.'],
  '14': ['Ben was hanged. Nobody wins.'],
  '14b': ['Ann was hanged. Nobody wins.'],
  '15': ['A tie hangs Ann and Ben. You and the village win.'],
  '15b': ['A tie hangs Ann and Cat. The Tanner wins. You lose.'],
  '16a': ['Ann was hanged. The Tanner wins. You lose.'],
  '16b': ['Ann was hanged. You lose to the Werewolves.'],
  '16c': ['Ann and Ben were hanged. You and the village win.'],
  '17a': ['Nobody died. You and the village win.', 'Nobody died. You win.'],
  '17b': ['Nobody died. You lose to the Werewolves.', 'Nobody died. You lose.'],
  '17c': [
    'A tie hangs Ann. You and the village win.',
    'Ann was hanged. You and the village win.',
    'A tie hangs Ann. You win.',
  ],
  '17d': ['A tie hangs Eve. Nobody wins.', 'Eve was hanged. Nobody wins.'],
  '17e': [
    'A tie hangs Ann. Ann shot Ben. You and the village win.',
    'Ann was hanged and shot Ben. You and the village win.',
  ],
  '17f': ['A tie hangs Ann and Ben. You lose to the Werewolves.'],
  '18': ['A tie hangs Ben. You and the village win.'],
  '18b': ['Nobody died. You lose to the Werewolves.'],
};

const _papers = {
  BoldPaper.plain: ['14', '14b', '17d'],
  BoldPaper.red: [
    '11b', '11d', '12', '12c', '15b', '16a', '16b', '17b', '17f', '18b', //
  ],
};

void main() {
  test('the cases are the ones with words here', () {
    expect(endCases.map(_number), unorderedEquals(_said.keys));
  });

  for (final c in endCases) {
    group(c.name, () {
      final result = BoldResult(c.outcome, c.idOf('Eve'));
      List<String> where(bool Function(int i) test) => [
        for (final (i, s) in result.seats.indexed)
          if (test(i)) s.seat.name,
      ];

      test('the rope, the hole and the sprig', () {
        expect(where(result.hanged.contains), unorderedEquals(c.hanged));
        expect(where(result.wasShot), unorderedEquals(c.shot));
        expect(where((i) => result.seats[i].won), unorderedEquals(c.winners));
        expect(
          result.shots.values.map((i) => result.seats[i].seat.name).toSet(),
          c.shot.toSet(),
        );
      });

      test('the arrows and the papers', () {
        final places = _places(result);
        expect(where((i) => places[i].dead), [...where(_died(c, result))]);
        for (final (i, s) in result.seats.indexed) {
          final vote = c.votes[s.seat.name]!;
          final arrow = places[i].arrow;
          final by = '${s.seat.name} for $vote';
          if (vote == 'gave none') {
            expect(arrow, isNull, reason: by);
            continue;
          }
          final says = vote == 'no one' ? 'No one' : vote;
          expect(arrow!.lines.join(' '), says, reason: by);
          expect(
            arrow.red,
            c.hanged.contains(vote) || c.shot.contains(vote),
            reason: by,
          );
        }
      });

      test('the banner', () {
        final said = _said[_number(c)]!;
        expect(result.sayings.take(said.length).map((s) => '$s'), said);
        final paper = _papers.entries
            .where((e) => e.value.contains(_number(c)))
            .firstOrNull;
        expect(result.paper, paper?.key ?? BoldPaper.village);
      });
    });
  }

  test('the viewer stands last, the others in seat order', () {
    final result = BoldResult(endCases.first.outcome, 2);
    expect(result.seats.map((s) => s.seat.name), [
      'Ann', 'Cat', 'Dan', 'Eve', 'Ben', //
    ]);
    expect(result.viewer, 4);
  });

  test('who won is the list of players who did, never the team', () {
    BoldResult ended({required List<String> teams, List<String>? winners}) {
      final c = EndCase({
        'case': 'a team without a winner',
        'cards at the end': {'Ann': 'tanner', 'Dev': 'seer', 'Eve': 'minion'},
        'votes': {'Ann': 'Dev', 'Dev': 'Ann', 'Eve': 'Dev'},
        'hanged': ['Dev'],
        'shot by the Hunter': <String>[],
        'winners': winners ?? <String>[],
        'teams that win': teams,
      });
      return BoldResult(c.outcome, c.idOf('Eve'));
    }

    final nobody = ended(teams: ['village']);
    expect('${nobody.sayings.first}', 'Dev was hanged. Nobody wins.');
    expect(nobody.paper, BoldPaper.plain);
    final you = ended(teams: const [], winners: ['Eve']);
    expect(
      '${you.sayings.first}',
      'Dev was hanged. You and the Werewolves win.',
    );
    expect(you.paper, BoldPaper.red);
  });
}

String _number(EndCase c) => c.name.split(' ').first;

bool Function(int) _died(EndCase c, BoldResult result) =>
    (i) => [...c.hanged, ...c.shot].contains(result.seats[i].seat.name);

List<BoldPlace> _places(BoldResult result) => placeBoldVotes(
  BoldBoard(
    width: 411,
    card: const Size(80, 100),
    nameSize: 16,
    seats: [
      for (final (i, _) in result.seats.indexed)
        Offset(i.isEven ? 80 : 330, 200 + 140.0 * (i ~/ 2)),
    ],
    middleWords: const [],
    noOne: 'No one',
  ),
  [
    for (final (i, s) in result.seats.indexed)
      BoldSeat(
        name: s.seat.name,
        roleWord: const Size(70, 16),
        vote: result.votes[i],
      ),
  ],
  hanged: result.hanged,
  shots: result.shots,
  names: BoldNames((text, size) => text.length * size / 2),
);
