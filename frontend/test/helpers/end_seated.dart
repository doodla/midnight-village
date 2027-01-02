import 'package:midnight_village/design_system/skin/art_set.dart';

import 'outcome_samples.dart';

// Tables written out seat by seat, for the night told on the end board: who
// was dealt what, whose card a Robber took, who voted for whom. Off the
// contract: no recorded game is these.

/// One seat: a name, the card dealt, whom they vote for (null: no one).
typedef Seated = ({String name, String role, String? votes});

/// Who looked at center cards, in which role, and the cards' places (0 to 2).
typedef Peeked = ({String by, String role, List<int> centers});

/// Whoever took a card in the night, and whose.
typedef Took = ({String robber, String from});

/// The results of a table of [seats] at which each of [hanged] hangs; [peeked]
/// comes first in the night, then [took].
/// A Werewolf's death is the village's win, no death of one the Werewolves';
/// with no Werewolf among the players the village wins when nobody hangs, and
/// else nobody does.
Map<String, dynamic> seatedEnd(
  List<Seated> seats, {
  required List<String> hanged,
  Peeked? peeked,
  Took? took,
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
      if (peeked case (:final by, :final role, :final centers))
        {
          'step': 1,
          'window': 2,
          'order_group': 2,
          'role': role,
          'actors': [idOf(by)],
          'doppelganger_actors': <int>[],
          'action': 'peek_center',
          'made_by_server': false,
          'looked_at': [
            for (final i in centers)
              {'center_index': i, 'card_id': 'k${seats.length + i}'},
          ],
          'team': <int>[],
          'copied_role': null,
          'moves': <Object?>[],
          'positions_after': atDeal,
        },
      for (final (i, swap) in [
        if (took case (:final robber, :final from))
          (role: 'Robber', by: robber, a: robber as Object, b: from as Object),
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
  peeked: (by: 'Bea', role: 'Werewolf', centers: [1]),
  took: (robber: 'Cal', from: 'Bea'),
  center: ['Werewolf', 'Villager', 'Drunk'],
);

/// Eight with no Werewolf among them, and Ada hanged: nobody wins, so every
/// card is small, and Bea the Seer, beside the lantern, looks at two.
Map<String, dynamic> endEightByTheLantern() => seatedEnd(
  [
    for (final (name, role) in const [
      ('Ada', 'Robber'), ('Bea', 'Seer'), ('Cal', 'Villager'), //
      ('Dan', 'Villager'), ('Eve', 'Villager'), ('Fay', 'Hunter'),
      ('Gil', 'Mason'), ('Hal', 'Mason'),
    ])
      (name: name, role: role, votes: name == 'Ada' ? 'Cal' : 'Ada'),
  ],
  hanged: ['Ada'],
  peeked: (by: 'Bea', role: 'Seer', centers: [0, 1]),
  center: ['Troublemaker', 'Werewolf', 'Werewolf'],
);
