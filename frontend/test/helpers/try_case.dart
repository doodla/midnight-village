/// A results body from a row of the board's case table (off the contract:
/// only what the trial's endings read is right in it). [end]: each player's
/// card at the end, `doppelganger/<copied>` for one who copied. [saw]: the
/// Seer's look, `Ann: Ben`, told [told]; [swapped]: two players whose cards
/// changed places after it.
Map<String, dynamic> tryCase({
  required Map<String, String> end,
  required List<String> teams,
  required List<String> winners,
  List<String> hanged = const [],
  List<String> shot = const [],
  List<String> center = const ['Villager', 'Villager', 'Robber'],
  Map<String, String> saw = const {},
  Map<String, String> sawAsDoppelganger = const {},
  List<String> swapped = const [],
  List<String> practice = const [],
  bool told = true,
}) {
  const tokens = ['hare', 'moth', 'thorn', 'spindle', 'key', 'bell'];
  final names = [...end.keys];
  int id(String name) => names.indexOf(name) + 1;
  String role(String name) => end[name]!.split('/').first;
  final copied = end.values
      .where((r) => r.contains('/'))
      .map((r) => r.split('/').last)
      .firstOrNull;
  String team(String name) => switch (end[name]!.split('/').last) {
    'Werewolf' || 'Minion' => 'werewolf',
    'Tanner' => 'neutral',
    _ => 'village',
  };
  final at = {for (final n in names) '${id(n)}': 'k${id(n)}'};
  final before = {...at};
  if (swapped case [final a, final b]) {
    before['${id(a)}'] = at['${id(b)}']!;
    before['${id(b)}'] = at['${id(a)}']!;
  }
  Map<String, dynamic> places(Map<String, String> players) => {
    'players': {...players},
    'center': ['c0', 'c1', 'c2'],
  };
  final steps = <Map<String, dynamic>>[];
  void step(
    String acts,
    String action,
    List<int> actors,
    Map<String, String> after, {
    List<Map<String, dynamic>> looked = const [],
    List<int> doppelganger = const [],
    String? copies,
  }) => steps.add({
    'step': steps.length + 1,
    'window': 2,
    'order_group': 2,
    'role': acts,
    'actors': actors,
    'doppelganger_actors': doppelganger,
    'action': action,
    'made_by_server': false,
    'looked_at': looked,
    'team': <int>[],
    'copied_role': copies,
    'moves': <Map<String, dynamic>>[],
    'positions_after': places(after),
  });
  if (copied != null) {
    step(
      'Doppelganger',
      'copy',
      [id(names.firstWhere((n) => end[n]!.contains('/')))],
      before,
      copies: copied,
    );
  }
  for (final (looks, twin) in [(saw, false), (sawAsDoppelganger, true)]) {
    for (final MapEntry(key: seer, value: seen) in looks.entries) {
      step(
        'Seer',
        'peek_player',
        [id(seer)],
        before,
        doppelganger: [if (twin) id(seer)],
        looked: [
          {'player_id': id(seen), 'card_id': before['${id(seen)}']},
        ],
      );
    }
  }
  if (swapped.isNotEmpty) step('Troublemaker', 'swap_others', [1], at);
  return {
    'winning_teams': teams,
    'reason': '',
    'eliminated_players': <Map<String, dynamic>>[],
    'players': [
      for (final (i, n) in names.indexed)
        {
          'player_id': id(n),
          'display_name': n,
          'token': tokens[i],
          'seat': i,
          'original_role': role(n),
          'final_role': role(n),
          'team': team(n),
          'is_eliminated': hanged.contains(n) || shot.contains(n),
          'elimination_reason': hanged.contains(n)
              ? 'vote'
              : shot.contains(n)
              ? 'hunter_chain'
              : null,
          'outcome': winners.contains(n) ? 'win' : 'lose',
          'vote_target_id': null,
          'voted_no_one': false,
          'again': false,
          'left': false,
          if (practice.contains(n)) 'practice': true,
        },
    ],
    'center_cards': center,
    'night_actions_log': <Map<String, dynamic>>[],
    'night_timeline': !told
        ? null
        : {
            'seats': [for (final n in names) id(n)],
            'cards': [
              for (final n in names)
                {
                  'card_id': 'k${id(n)}',
                  'role': role(n),
                  'werewolf': end[n]!.endsWith('Werewolf'),
                },
              for (final (i, r) in center.indexed)
                {'card_id': 'c$i', 'role': r, 'werewolf': r == 'Werewolf'},
            ],
            'dealt': places(before),
            'steps': steps,
            'final': places(at),
            'center_moved': [false, false, false],
          },
  };
}
