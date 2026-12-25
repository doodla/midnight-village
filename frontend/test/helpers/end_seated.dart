import 'package:midnight_village/design_system/skin/art_set.dart';

import 'outcome_samples.dart';

// Tables written out seat by seat, for the end board's rule of what is in view
// as it opens (docs/specs/frontend/end-board.md, section 3, rule 9): who was
// dealt what, whose card a Robber took, who voted for whom. Off the contract
// (no recorded game is these); the night is told, so the foot has all its rows.

/// One seat: a name, the card dealt, whom they vote for (null: no one).
typedef Seated = ({String name, String role, String? votes});

/// The lone Werewolf who looked at a center card, and its place (0 to 2).
typedef Peeked = ({String by, int center});

/// Whoever took a card in the night, and whose.
typedef Took = ({String robber, String from});

/// One swap in the night: who made it, in which role, and the two cards that
/// change places, each a player's name or a center card's place (0 to 2).
typedef Swap = ({String role, String by, Object a, Object b});

/// The results of a table of [seats] at which each of [hanged] hangs; [peeked]
/// comes first in the night; [took] is its first swap, then [moves] in order.
/// A Werewolf's death is the village's win, no death of one the Werewolves';
/// with no Werewolf among the players the village wins when nobody hangs, and
/// else nobody does.
Map<String, dynamic> seatedEnd(
  List<Seated> seats, {
  required List<String> hanged,
  Peeked? peeked,
  Took? took,
  List<Swap> moves = const [],
  List<String> center = const ['Werewolf', 'Drunk', 'Troublemaker'],
}) => offContractResults(
  'results',
  offContract: true,
  edit: (results) {
    final like = (results['players'] as List).first as Map<String, dynamic>;
    final people = TokenId.people.toList();
    int idOf(String name) => 1 + seats.indexWhere((s) => s.name == name);
    final roles = [for (final s in seats) s.role, ...center];
    // Which card lies where: the seats in order, then the center's three.
    final at = [for (var i = 0; i < roles.length; i++) i];
    int placeOf(Object who) =>
        who is int ? seats.length + who : idOf(who as String) - 1;
    Map<String, Object?> sideOf(Object who) =>
        who is int ? {'center_index': who} : {'player_id': idOf(who as String)};
    Map<String, Object?> laid() => {
      'players': {
        for (var i = 0; i < seats.length; i++) '${i + 1}': 'k${at[i]}',
      },
      'center': [for (final card in at.skip(seats.length)) 'k$card'],
    };
    final atDeal = laid();
    final steps = [
      if (peeked case (:final by, :final center))
        {
          'step': 1,
          'window': 2,
          'order_group': 2,
          'role': 'Werewolf',
          'actors': [idOf(by)],
          'doppelganger_actors': <int>[],
          'action': 'peek_center',
          'made_by_server': false,
          'looked_at': [
            {'center_index': center, 'card_id': 'k${seats.length + center}'},
          ],
          'team': <int>[],
          'copied_role': null,
          'moves': <Object?>[],
          'positions_after': atDeal,
        },
      for (final (i, swap) in [
        if (took case (:final robber, :final from))
          (role: 'Robber', by: robber, a: robber as Object, b: from as Object),
        ...moves,
      ].indexed)
        () {
          final (:role, :by, :a, :b) = swap;
          final (cardA, cardB) = (at[placeOf(a)], at[placeOf(b)]);
          at[placeOf(a)] = cardB;
          at[placeOf(b)] = cardA;
          return {
            'step': i + (peeked == null ? 1 : 2),
            'window': i + 2,
            'order_group': i + 3,
            'role': role,
            'actors': [idOf(by)],
            'doppelganger_actors': <int>[],
            'action': switch (role) {
              'Robber' => 'swap_with_player',
              'Drunk' => 'swap_with_center',
              _ => 'swap_others',
            },
            'made_by_server': false,
            'looked_at': [
              if (role == 'Robber') {...sideOf(b), 'card_id': 'k$cardB'},
            ],
            'team': <int>[],
            'copied_role': null,
            'moves': [
              {'card_id': 'k$cardA', 'from': sideOf(a), 'to': sideOf(b)},
              {'card_id': 'k$cardB', 'from': sideOf(b), 'to': sideOf(a)},
            ],
            'positions_after': laid(),
          };
        }(),
    ];
    final held = {for (final (i, s) in seats.indexed) s.name: roles[at[i]]};
    final wolves = held.values.contains('Werewolf');
    final village = wolves
        ? hanged.any((name) => held[name] == 'Werewolf')
        : hanged.isEmpty;
    final nobodyWins = !wolves && hanged.isNotEmpty;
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
          'outcome': !nobodyWins && wolfish(s.name) != village ? 'win' : 'lose',
          'vote_target_id': s.votes == null ? null : idOf(s.votes!),
          'voted_no_one': s.votes == null,
          'again': false,
          'left': false,
        },
    ];
    results['winning_teams'] = [
      if (!nobodyWins) village ? 'village' : 'werewolf',
    ];
    results['eliminated_players'] = [
      for (final name in hanged)
        {
          'player_id': idOf(name),
          'display_name': name,
          'role': held[name],
          'elimination_reason': 'vote',
        },
    ];
    results['center_cards'] = [
      for (final card in at.skip(seats.length)) roles[card],
    ];
    results['night_actions_log'] = <Object?>[];

    results['night_timeline'] = {
      'seats': [for (final s in seats) idOf(s.name)],
      'cards': [
        for (final (i, role) in roles.indexed)
          {'card_id': 'k$i', 'role': role, 'werewolf': role == 'Werewolf'},
      ],
      'dealt': atDeal,
      'steps': steps,
      'final': laid(),
      'center_moved': [
        for (var i = seats.length; i < roles.length; i++) at[i] != i,
      ],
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

/// Seven: four votes hang Bea, three go to no one; Bea and Cal hold each
/// other's card, and the Werewolves win.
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

/// Five who all vote for no one, and nobody hangs: Bea robs Cal, Dan swaps the
/// two back, and Eve the Drunk takes the center's Villager.
Map<String, dynamic> endFiveNoOne() => seatedEnd(
  [
    (name: 'Ada', role: 'Seer', votes: null),
    (name: 'Bea', role: 'Robber', votes: null),
    (name: 'Cal', role: 'Insomniac', votes: null),
    (name: 'Dan', role: 'Troublemaker', votes: null),
    (name: 'Eve', role: 'Drunk', votes: null),
  ],
  hanged: [],
  moves: [
    (role: 'Robber', by: 'Bea', a: 'Bea', b: 'Cal'),
    (role: 'Troublemaker', by: 'Dan', a: 'Bea', b: 'Cal'),
    (role: 'Drunk', by: 'Eve', a: 'Eve', b: 2),
  ],
  center: ['Werewolf', 'Werewolf', 'Villager'],
);

/// Four: Bea, the lone Werewolf, looks at the middle center card, and Cal the
/// Robber takes her card; the vote hangs Cal.
Map<String, dynamic> endFourPeeked() => seatedEnd(
  [
    (name: 'Ada', role: 'Seer', votes: 'Cal'),
    (name: 'Bea', role: 'Werewolf', votes: 'Cal'),
    (name: 'Cal', role: 'Robber', votes: 'Bea'),
    (name: 'Dan', role: 'Villager', votes: 'Cal'),
  ],
  hanged: ['Cal'],
  peeked: (by: 'Bea', center: 1),
  took: (robber: 'Cal', from: 'Bea'),
  center: ['Werewolf', 'Villager', 'Drunk'],
);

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
