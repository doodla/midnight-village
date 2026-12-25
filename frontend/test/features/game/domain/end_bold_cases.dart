import 'dart:convert';
import 'dart:io';

import 'package:midnight_village/features/game/domain/game_outcome.dart';

import '../../../helpers/contract/server_json.dart';

/// An end the rules' tests have too (the server's `board_cases.json`): the
/// cards at the end, every vote, and what the rules make of them.
class EndCase {
  EndCase(this._json);

  final Map<String, dynamic> _json;

  String get name => _json['case'] as String;
  late final Map<String, String> cards = (_json['cards at the end'] as Map)
      .cast();
  late final Map<String, String> votes = (_json['votes'] as Map).cast();
  late final List<String> hanged = (_json['hanged'] as List).cast();
  late final List<String> shot = (_json['shot by the Hunter'] as List).cast();
  late final List<String> winners = (_json['winners'] as List).cast();
  late final List<String> teams = switch (_json['teams that win']) {
    final List<dynamic> teams => teams.cast(),
    _ => const [],
  };

  List<String> get names => cards.keys.toList();
  int idOf(String name) => names.indexOf(name) + 1;

  /// The case as the server sends it.
  GameOutcome get outcome {
    final copied = {
      for (final MapEntry(:key, :value) in cards.entries)
        if (value.split(', as ') case [_, final copy]) key: copy,
    };
    final results = serverResults(
      winningTeams: [for (final t in teams) t == 'tanner' ? 'neutral' : t],
      centerCards: const ['Werewolf', 'Drunk', 'Villager'],
      players: [
        for (final MapEntry(:key, :value) in cards.entries)
          ResultSeat(
            (id: idOf(key), name: key),
            originalRole: _cased(value.split(', as ').first),
            team: switch (copied[key] ?? value) {
              'werewolf' || 'minion' => 'werewolf',
              'tanner' => 'neutral',
              _ => 'village',
            },
            won: winners.contains(key),
            eliminatedBy: hanged.contains(key)
                ? 'vote'
                : (shot.contains(key) ? 'hunter_chain' : null),
            votedFor: cards.containsKey(votes[key]) ? idOf(votes[key]!) : null,
            votedNoOne: votes[key] == 'no one',
          ),
      ],
    );
    if (copied.entries.firstOrNull case final copy?) {
      final timeline = results['night_timeline'] as Map<String, dynamic>;
      timeline['steps'] = [
        {
          'step': 1,
          'window': 1,
          'order_group': 1,
          'role': 'Doppelganger',
          'actors': [idOf(copy.key)],
          'doppelganger_actors': [idOf(copy.key)],
          'action': 'copy',
          'made_by_server': false,
          'looked_at': <dynamic>[],
          'team': <dynamic>[],
          'copied_role': _cased(copy.value),
          'moves': <dynamic>[],
          'positions_after': timeline['dealt'],
        },
      ];
    }
    return GameOutcome.fromJson(results);
  }
}

String _cased(String role) => role[0].toUpperCase() + role.substring(1);

final endCases = [
  for (final json
      in (jsonDecode(
                File(
                  'test/features/game/domain/end_bold_cases.json',
                ).readAsStringSync(),
              )
              as List)
          .cast<Map<String, dynamic>>())
    EndCase(json),
];
