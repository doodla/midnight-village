import 'dart:math' as math;

import 'package:midnight_village/design_system/skin/art_set.dart';

import 'outcome_samples.dart';

// Tables of 3 to 10 drawn from a seed, for the rules that must hold at every
// size and seating (no recording has them all). Off the contract: who dies and
// who wins agree with each other, and no night is told.

enum TableEnd { villageWrong, werewolfHanged, tie, hunter, tanner, nobody }

const _short = [
  'Ana', 'Ben', 'Cleo', 'Dev', 'Esme', //
  'Fin', 'Gus', 'Hana', 'Ivan', 'Judy',
];
const _long = [
  'Christopher', 'Maximiliano', 'Jo', 'Esmeralda', 'Bartholomew', //
  'Rosalind Fairweather', 'Ida', 'Penelope', 'Wolfgang', 'Annabelle Whitlock',
];

/// The results of a table of [n] from [seed] that ended as [end], with one or
/// two living Werewolves; some cards moved in the night.
Map<String, dynamic> tableOf(
  int n, {
  required int seed,
  required TableEnd end,
  bool longNames = false,
}) => offContractResults(
  'results',
  offContract: true,
  edit: (results) {
    final random = math.Random(seed * 1000 + n * 10 + end.index);
    final like = (results['players'] as List).first as Map<String, dynamic>;
    final seats = [for (var i = 1; i <= n; i++) i]..shuffle(random);
    // The first of the shuffled seats are the ones the end is about.
    final hanged = switch (end) {
      TableEnd.nobody => <int>[],
      TableEnd.tie => seats.take(2).toList(),
      _ => [seats.first],
    };
    final pick = end == TableEnd.hunter ? seats[1] : null;
    final rest = seats.skip(hanged.length + (pick == null ? 0 : 1)).toList();
    final roles = {for (final id in seats) id: 'Villager'};
    if (end == TableEnd.werewolfHanged) roles[hanged.first] = 'Werewolf';
    if (end == TableEnd.hunter) roles[hanged.first] = 'Hunter';
    if (end == TableEnd.tanner) roles[hanged.first] = 'Tanner';
    if (end == TableEnd.tie && random.nextBool()) {
      roles[hanged.last] = 'Werewolf';
    }
    final wolves = math.min(rest.length, n < 5 ? 1 : 1 + random.nextInt(2));
    for (final id in rest.take(wolves)) {
      roles[id] = 'Werewolf';
    }
    for (final (i, id) in rest.skip(wolves).indexed) {
      const others = ['Seer', 'Troublemaker', 'Minion', 'Insomniac', 'Drunk'];
      if (i < others.length) roles[id] = others[i];
    }
    final dead = {...hanged, ?pick};
    final winner = dead.any((id) => roles[id] == 'Werewolf')
        ? 'village'
        : end == TableEnd.tanner
        ? 'tanner'
        : 'werewolf';
    // Everyone else votes for the hanged (shared out when two hang), but for
    // up to two strays; with nobody hanged each votes for the next.
    final votes = <int, int>{};
    if (hanged.isEmpty) {
      for (var i = 0; i < n; i++) {
        votes[seats[i]] = seats[(i + 1) % n];
      }
    } else if (hanged.length == 2) {
      votes[hanged[0]] = hanged[1];
      votes[hanged[1]] = hanged[0];
      for (final (i, id) in rest.indexed) {
        votes[id] = i == rest.length - 1 && rest.length.isOdd
            ? rest.first
            : hanged[i % 2];
      }
    } else {
      final strays = n < 6 ? 0 : random.nextInt(3);
      for (final (i, id) in seats.skip(1).indexed) {
        votes[id] = i < strays ? seats[(i + 3) % n] : hanged.first;
      }
      votes[hanged.first] = pick ?? seats[1];
    }
    final names = longNames ? _long : _short;
    String teamOf(String role) => switch (role) {
      'Werewolf' || 'Minion' => 'werewolf',
      'Tanner' => 'neutral',
      _ => 'village',
    };
    final people = TokenId.people.toList();
    results['players'] = [
      for (var id = 1; id <= n; id++)
        {
          ...like,
          'player_id': id,
          'display_name': names[id - 1],
          'token': people[id - 1].name,
          'seat': id - 1,
          'original_role': random.nextInt(3) == 0 ? 'Robber' : roles[id],
          'final_role': roles[id],
          'team': teamOf(roles[id]!),
          'is_eliminated': dead.contains(id),
          'elimination_reason': hanged.contains(id)
              ? 'vote'
              : id == pick
              ? 'hunter_chain'
              : null,
          'vote_target_id': votes[id],
          'outcome':
              teamOf(roles[id]!) == winner ||
                  winner == 'tanner' && hanged.contains(id)
              ? 'win'
              : 'lose',
        },
    ];
    results['winning_teams'] = [winner];
    results['eliminated_players'] = [
      for (final id in dead)
        {
          'player_id': id,
          'display_name': names[id - 1],
          'role': roles[id],
          'elimination_reason': id == pick ? 'hunter_chain' : 'vote',
        },
    ];
    results['night_actions_log'] = <Object?>[];
    results['night_timeline'] = null;
  },
);
