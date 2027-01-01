import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/domain/end_banner.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';

import '../../../helpers/contract/server_json.dart';
import '../../../helpers/outcome_samples.dart';

// The end board's banner (docs/specs/frontend/end-board.md, section 4): every sentence, from the recorded
// results and who is looking.

EndBanner _banner(String sample, String viewer) {
  final results = recordedResults(sample);
  final id =
      (results['players'] as List).cast<Map<String, dynamic>>().firstWhere(
            (p) => p['display_name'] == viewer,
          )['player_id']
          as int;
  return endBannerOf(GameOutcome.fromJson(results), id);
}

/// The sentence of seat [seat] (from 0) where [roles] are the cards held at
/// the end, the seats [hanged] were voted out and [winningTeams] won.
String _table(
  List<String> roles, {
  required Set<int> hanged,
  required List<String> winningTeams,
  required int seat,
}) {
  String teamOf(String role) => switch (role) {
    'Werewolf' || 'Minion' => 'werewolf',
    'Tanner' => 'neutral',
    _ => 'village',
  };
  final results = serverResults(
    winningTeams: winningTeams,
    players: [
      for (final (i, role) in roles.indexed)
        ResultSeat(
          (id: i + 1, name: 'P$i'),
          originalRole: role,
          team: teamOf(role),
          won: teamOf(role) == 'neutral'
              ? hanged.contains(i)
              : winningTeams.contains(teamOf(role)),
          eliminatedBy: hanged.contains(i) ? 'vote' : null,
        ),
    ],
  );
  return endBannerOf(GameOutcome.fromJson(results), seat + 1).spoken;
}

/// The banner for seat 0 where each seat votes for the seat in [votes] ([_no]:
/// for no one; null: no vote given), [hanged] hang and the Hunter takes [took].
EndBanner _voted(List<int?> votes, {required Set<int> hanged, int? took}) {
  const names = ['Ana', 'Ben', 'Cleo', 'Dev', 'Esme', 'Fin', 'Gus'];
  return endBannerOf(
    GameOutcome.fromJson(
      serverResults(
        winningTeams: ['werewolf'],
        players: [
          for (final (i, vote) in votes.indexed)
            ResultSeat(
              (id: i + 1, name: names[i]),
              originalRole: hanged.contains(i) && took != null
                  ? 'Hunter'
                  : 'Villager',
              won: false,
              eliminatedBy: hanged.contains(i)
                  ? 'vote'
                  : i == took
                  ? 'hunter_chain'
                  : null,
              votedFor: vote == null || vote == _no ? null : vote + 1,
              votedNoOne: vote == _no,
            ),
        ],
      ),
    ),
    1,
  );
}

const _no = -1;

void main() {
  group('line one, who was hanged', () {
    test('one name, two names, the Hunter\'s pick, no one', () {
      expect(
        _banner('results_doppelganger', 'Ana').forms.first,
        'Cleo hanged. You and the village win.',
      );
      expect(
        _banner('results_tie', 'Ana').forms.first,
        'A tie hangs Cleo and Dev. You and the village win.',
      );
      expect(
        _banner('results', 'Ana').forms.first,
        'Fin hanged, Esme too. You and the village win.',
      );
      expect(
        _banner('results_nobody_dies', 'Ben').forms.first,
        'No one hanged. You lose to the Werewolves.',
      );
    });
  });

  group('a tie is the reason they hang', () {
    const lose = 'You lose to the Werewolves.';

    test('three votes to three, one hanged: said and spoken', () {
      final banner = _voted([_no, 3, 3, _no, 3, _no], hanged: {3});
      expect(banner.spoken, 'A tie hangs Dev. $lose');
      expect(banner.forms, [
        'A tie hangs Dev. $lose',
        'A tie hangs Dev. You lose.',
        'Dev hanged. $lose',
        'Dev hanged. You lose.',
        '1 hanged. $lose',
        '1 hanged. You lose.',
      ]);
    });

    test('the recorded game, two votes to two', () {
      expect(
        _banner('results_no_one_ties', 'Ana').spoken,
        startsWith('A tie hangs Dev. '),
      );
    });

    test('two hanged, both level with No one', () {
      expect(
        _voted([_no, 3, 2, 2, 3, _no], hanged: {2, 3}).spoken,
        'A tie hangs Cleo and Dev. $lose',
      );
    });

    test('two hanged: without room the names stay and the tie goes', () {
      expect(_voted([3, 3, 3, 2, 2, 2], hanged: {2, 3}).forms, [
        'A tie hangs Cleo and Dev. $lose',
        'A tie hangs Cleo and Dev. You lose.',
        'Cleo and Dev hanged. $lose',
        'Cleo and Dev hanged. You lose.',
        '2 hanged. $lose',
        '2 hanged. You lose.',
      ]);
    });

    test('drawn: the tie only where it takes no line more', () {
      final banner = _voted([3, 3, 3, 2, 2, 2], hanged: {2, 3});
      // Fifty letters to a line.
      int lines(List<String> forms) => (forms.first.length / 50).ceil();
      expect(banner.drawn((_) => 2), banner.forms);
      expect(banner.drawn(lines).first, 'A tie hangs Cleo and Dev. You lose.');
      expect(
        banner.drawn((f) => f.first.startsWith('A tie') ? 3 : 2),
        banner.forms.skip(2),
      );
      final plain = _voted([3, 3, 3, 0], hanged: {3});
      expect(plain.drawn(lines), plain.forms);
    });

    test('the Hunter took someone: the ordinary sentence', () {
      expect(
        _voted([_no, 3, 3, 4, 3, _no, _no], hanged: {3}, took: 4).spoken,
        'Dev hanged, Esme too. $lose',
      );
    });

    test('players tie, No one behind or without a vote: a tie too', () {
      for (final votes in [
        [3, 3, 3, 2, 2, 2],
        [3, 3, 3, 2, 2, 2, _no],
      ]) {
        expect(
          _voted(votes, hanged: {2, 3}).spoken,
          'A tie hangs Cleo and Dev. $lose',
        );
      }
    });

    test('No one one vote behind: ordinary', () {
      expect(
        _voted([_no, 3, 3, _no, 3, 0], hanged: {3}).spoken,
        'Dev hanged. $lose',
      );
    });

    test('a player who gave no vote is not a vote for No one', () {
      expect(
        _voted([_no, 3, 3, _no, 3, null], hanged: {3}).spoken,
        'Dev hanged. $lose',
      );
      expect(
        _voted([null, 3, 3, null, 3, null], hanged: {3}).spoken,
        'Dev hanged. $lose',
      );
    });
  });

  group('line two, you', () {
    test('when you won: with the village, with the Werewolves, alone', () {
      expect(
        _banner('results_werewolves_win', 'Cleo').forms.first,
        'Fin hanged. You and the Werewolves win.',
      );
      expect(
        _banner('results_tanner_alone', 'Dev').forms.first,
        'Dev hanged. You win alone.',
      );
      expect(
        _banner('results_three_players', 'Ben').forms.first,
        'Ana hanged. You and the village win.',
      );
    });

    test('when you lost: to the village, to the Werewolves, to the Tanner', () {
      expect(
        _banner('results_doppelganger', 'Cleo').forms.first,
        'Cleo hanged. You lose to the village.',
      );
      expect(
        _banner('results_werewolves_win', 'Ana').forms.first,
        'Fin hanged. You lose to the Werewolves.',
      );
      expect(
        _banner('results_tanner_alone', 'Ana').forms.first,
        'Dev hanged. The Tanner wins. You lose.',
      );
    });

    test('every phone builds its own second line, the first is the same', () {
      for (final sample in ['results_werewolves_win', 'results_tie']) {
        final players = (recordedResults(sample)['players'] as List)
            .cast<Map<String, dynamic>>();
        final lines = {
          for (final p in players)
            _banner(sample, p['display_name'] as String).forms.first,
        };
        expect(lines.length, greaterThan(1), reason: sample);
        expect(lines.map((l) => l.split(' You').first).toSet().length, 1);
      }
    });
  });

  group('a Tanner is alone only as the only winner', () {
    test('another team in winning_teams: "You win."', () {
      for (final other in ['village', 'werewolf']) {
        final results = offContractResults(
          'results_tanner_alone',
          offContract: true,
          edit: (results) {
            results['winning_teams'] = ['tanner', other];
            for (final p in results['players'] as List) {
              if ((p as Map)['team'] == other) p['outcome'] = 'win';
            }
          },
        );
        final dev = (results['players'] as List)
            .cast<Map<dynamic, dynamic>>()
            .firstWhere((p) => p['display_name'] == 'Dev');
        final banner = endBannerOf(outcomeOf(results), dev['player_id'] as int);
        expect(banner.spoken, 'Dev hanged. You win.', reason: other);
        expect(banner.forms, ['Dev hanged. You win.', '1 hanged. You win.']);
      }
    });

    test('the village wins too, and another Tanner lives and loses', () {
      String at(int seat) => _table(
        [
          'Hunter',
          'Werewolf',
          'Tanner',
          'Villager',
          'Tanner',
          'Robber',
          'Villager',
        ],
        hanged: {1, 2},
        winningTeams: ['tanner', 'village'],
        seat: seat,
      );
      expect(at(2), 'A tie hangs P1 and P2. You win.');
      expect(at(4), 'A tie hangs P1 and P2. The Tanner wins. You lose.');
      expect(at(0), 'A tie hangs P1 and P2. You and the village win.');
    });

    test('the Werewolf team wins too', () {
      String at(int seat) => _table(
        ['Villager', 'Minion', 'Mason', 'Mason', 'Tanner'],
        hanged: {3, 4},
        winningTeams: ['tanner', 'werewolf'],
        seat: seat,
      );
      expect(at(4), 'A tie hangs P3 and P4. You win.');
      expect(at(1), 'A tie hangs P3 and P4. You and the Werewolves win.');
      expect(at(0), 'A tie hangs P3 and P4. The Tanner wins. You lose.');
    });

    test('two Tanners hang and both win: neither is alone', () {
      for (final seat in [1, 2]) {
        expect(
          _table(
            ['Villager', 'Tanner', 'Tanner', 'Werewolf'],
            hanged: {1, 2},
            winningTeams: ['tanner'],
            seat: seat,
          ),
          'A tie hangs P1 and P2. You win.',
        );
      }
    });
  });

  group('the paper', () {
    test('bone when the village wins, red when the Werewolves or the Tanner '
        'win, whoever is looking', () {
      final expected = {
        'results': false,
        'results_tie': false,
        'results_doppelganger': false,
        'results_three_players': false,
        'results_werewolves_win': true,
        'results_nobody_dies': true,
        'results_tanner_alone': true,
      };
      for (final MapEntry(key: sample, value: red) in expected.entries) {
        final players = (recordedResults(sample)['players'] as List)
            .cast<Map<String, dynamic>>();
        for (final p in players) {
          expect(
            _banner(sample, p['display_name'] as String).red,
            red,
            reason:
                '$sample for ${p['display_name']}: never red merely '
                'because this player lost',
          );
        }
      }
    });
  });

  group('shortened by rule, never by cutting a name', () {
    test('the whole sentence first, the least last', () {
      for (final sample in ['results', 'results_tie', 'results_tanner_alone']) {
        final forms = _banner(sample, 'Ana').forms;
        expect(forms.length, greaterThan(1));
        // The whole sentence is the longest, the last the shortest.
        for (final form in forms) {
          expect(form.length, lessThanOrEqualTo(forms.first.length));
          expect(form.length, greaterThanOrEqualTo(forms.last.length));
        }
        expect(forms.last, matches(RegExp(r' hanged\. You (win|lose)\.$')));
      }
      expect(
        _banner('results_tie', 'Ana').forms,
        contains('2 hanged. You win.'),
      );
    });

    test('a name is whole in a form or not in it at all', () {
      for (final sample in ['results', 'results_tie']) {
        final names = [
          for (final p in recordedResults(sample)['players'] as List)
            (p as Map)['display_name'] as String,
        ];
        for (final form in _banner(sample, 'Ana').forms) {
          for (final name in names) {
            final letters = RegExp(
              '\\b${name.substring(0, 2)}\\w*',
            ).allMatches(form).map((m) => m[0]);
            // Any word that starts like a name is that name, whole.
            for (final word in letters) {
              if (names.any((n) => n.startsWith(word!) && n != word)) {
                fail('"$word" is a name cut short in "$form"');
              }
            }
          }
        }
      }
    });

    test('nobody hanged has no count form', () {
      final forms = _banner('results_nobody_dies', 'Ana').forms;
      expect(forms.every((f) => f.startsWith('No one hanged.')), isTrue);
    });
  });
}
