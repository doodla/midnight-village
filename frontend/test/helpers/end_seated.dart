import 'package:midnight_village/design_system/skin/art_set.dart';

import 'outcome_samples.dart';

// Tables written out seat by seat, for the end board's rule of what is in view
// as it opens (docs/specs/frontend/end-board.md, section 3, rule 9): who was
// dealt what, whose card a Robber took, who voted for whom. Off the contract
// (no recorded game is these); the night is told, so the foot has all its rows.

/// One seat: a name, the card dealt, whom they vote for (null: no one).
typedef Seated = ({String name, String role, String? votes});

/// Whoever took a card in the night, and whose.
typedef Took = ({String robber, String from});

/// The results of a table of [seats] at which each of [hanged] hangs; [took]
/// is the night's one swap. A Werewolf's death is the village's win, no death
/// of one the Werewolves'.
Map<String, dynamic> seatedEnd(
  List<Seated> seats, {
  required List<String> hanged,
  Took? took,
  List<String> center = const ['Werewolf', 'Drunk', 'Troublemaker'],
}) => offContractResults(
  'results',
  offContract: true,
  edit: (results) {
    final like = (results['players'] as List).first as Map<String, dynamic>;
    final people = TokenId.people.toList();
    int idOf(String name) => 1 + seats.indexWhere((s) => s.name == name);
    final dealt = {for (final s in seats) s.name: s.role};
    final held = {...dealt};
    if (took case (:final robber, :final from)) {
      held[robber] = dealt[from]!;
      held[from] = dealt[robber]!;
    }
    final village = hanged.any((name) => held[name] == 'Werewolf');
    bool wolfish(String name) =>
        const {'Werewolf', 'Minion'}.contains(held[name]);
    results['players'] = [
      for (final (i, s) in seats.indexed)
        {
          ...like,
          'player_id': i + 1,
          'display_name': s.name,
          'token': people[i].name,
          'seat': i,
          'original_role': s.role,
          'final_role': held[s.name],
          'team': wolfish(s.name) ? 'werewolf' : 'village',
          'is_eliminated': hanged.contains(s.name),
          'elimination_reason': hanged.contains(s.name) ? 'vote' : null,
          'outcome': wolfish(s.name) != village ? 'win' : 'lose',
          'vote_target_id': s.votes == null ? null : idOf(s.votes!),
          'voted_no_one': s.votes == null,
          'again': false,
          'left': false,
        },
    ];
    results['winning_teams'] = [village ? 'village' : 'werewolf'];
    results['eliminated_players'] = [
      for (final name in hanged)
        {
          'player_id': idOf(name),
          'display_name': name,
          'role': held[name],
          'elimination_reason': 'vote',
        },
    ];
    results['center_cards'] = center;
    results['night_actions_log'] = <Object?>[];

    Map<String, Object?> laid(Map<String, int> at) => {
      'players': {for (final s in seats) '${idOf(s.name)}': 'k${at[s.name]}'},
      'center': [for (var i = 0; i < 3; i++) 'k${seats.length + i}'],
    };
    final atDeal = {for (final (i, s) in seats.indexed) s.name: i};
    final atDawn = {...atDeal};
    if (took case (:final robber, :final from)) {
      atDawn[robber] = atDeal[from]!;
      atDawn[from] = atDeal[robber]!;
    }
    final roles = [for (final s in seats) s.role, ...center];
    results['night_timeline'] = {
      'seats': [for (final s in seats) idOf(s.name)],
      'cards': [
        for (final (i, role) in roles.indexed)
          {'card_id': 'k$i', 'role': role, 'werewolf': role == 'Werewolf'},
      ],
      'dealt': laid(atDeal),
      'steps': [
        if (took case (:final robber, :final from))
          {
            'step': 1,
            'window': 2,
            'order_group': 3,
            'role': 'Robber',
            'actors': [idOf(robber)],
            'doppelganger_actors': <int>[],
            'action': 'swap_with_player',
            'made_by_server': false,
            'looked_at': [
              {'player_id': idOf(from), 'card_id': 'k${atDeal[from]}'},
            ],
            'team': <int>[],
            'copied_role': null,
            'moves': [
              {
                'card_id': 'k${atDeal[robber]}',
                'from': {'player_id': idOf(robber)},
                'to': {'player_id': idOf(from)},
              },
              {
                'card_id': 'k${atDeal[from]}',
                'from': {'player_id': idOf(from)},
                'to': {'player_id': idOf(robber)},
              },
            ],
            'positions_after': laid(atDawn),
          },
      ],
      'final': laid(atDawn),
      'center_moved': [false, false, false],
    };
  },
);

const _names = [
  'Ada', 'Bea', 'Cal', 'Dan', 'Eve', //
  'Fay', 'Gil', 'Hal', 'Ivy', 'Jon',
];
const _longNames = [
  'Christopher', 'Maximiliano', 'Jo', 'Esmeralda', 'Bartholomew', //
  'Rosalind', 'Ida', 'Penelope', 'Wolfgang', 'Annabelle',
];
const _cards = [
  'Seer', 'Werewolf', 'Robber', 'Hunter', 'Villager', //
  'Villager', 'Troublemaker', 'Insomniac', 'Werewolf', 'Mason',
];

/// A table of [n] (3 to 10) with a vote each: [votes], by seat, whom each
/// votes for (a seat, or null for no one). With [took], Cal the Robber took
/// Bea's Werewolf.
Map<String, dynamic> votedEnd(
  int n, {
  required List<int?> votes,
  List<int> hanged = const [],
  bool took = false,
  bool longNames = false,
}) {
  final names = longNames ? _longNames : _names;
  return seatedEnd(
    [
      for (var i = 0; i < n; i++)
        (
          name: names[i],
          role: _cards[i],
          votes: votes[i] == null ? null : names[votes[i]!],
        ),
    ],
    hanged: [for (final i in hanged) names[i]],
    took: took ? (robber: names[2], from: names[1]) : null,
  );
}

/// The seven at the table where the fault was seen: four votes hang Bea, three
/// go to no one; Bea and Cal hold each other's card, and the Werewolves win.
Map<String, dynamic> endSevenFourAndThree() =>
    votedEnd(7, votes: [1, null, 1, 1, 1, null, null], hanged: [1], took: true);

/// The same seven, six votes on Bea, hers on Cal.
Map<String, dynamic> endSevenSixVotes() =>
    votedEnd(7, votes: [1, 2, 1, 1, 1, 1, 1], hanged: [1], took: true);

/// The same seven, six votes for no one and Ada's on Bea: nobody hangs.
Map<String, dynamic> endSevenNoOne() =>
    votedEnd(7, votes: [1, null, null, null, null, null, null], took: true);

/// Six: four votes hang Bea, two go to no one.
Map<String, dynamic> endSixFourAndTwo() =>
    votedEnd(6, votes: [1, null, 1, 1, 1, null], hanged: [1], took: true);

/// The ends a table of [n] is held to: by what hangs, as [votedEnd] seats it.
/// Village and Werewolf wins both, so the taller cards of the winners count.
Map<String, Map<String, dynamic>> seatedEnds(int n, {bool longNames = false}) {
  Map<String, dynamic> end(
    int? Function(int seat) vote, {
    List<int> hanged = const [],
    bool took = false,
  }) => votedEnd(
    n,
    votes: [for (var i = 0; i < n; i++) vote(i)],
    hanged: hanged,
    took: took,
    longNames: longNames,
  );
  final most = n ~/ 2 + 1;
  return {
    'one-hanged': end((i) => i == 1 ? 0 : 1, hanged: [1]),
    'one-hanged-moved': end((i) => i == 1 ? 0 : 1, hanged: [1], took: true),
    'one-and-no-one': end(
      (i) => i != 1 && i <= most ? 1 : null,
      hanged: [1],
      took: true,
    ),
    if (n >= 4)
      'two-hanged': end((i) => i == 1 || i.isEven ? 0 : 1, hanged: [0, 1]),
    if (n >= 6)
      'three-hanged': end((i) => (i + 1) % 3, hanged: [0, 1, 2], took: true),
    'no-one': end((i) => i == 0 ? 1 : null),
    'one-vote-each': end((i) => (i + 1) % n),
  };
}
