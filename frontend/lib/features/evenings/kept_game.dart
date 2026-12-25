import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../features/game/domain/game_me.dart';
import '../game/domain/game_outcome.dart';

/// One finished game as this phone keeps it: what the end board showed
/// everybody, and no more (no night actions, no talk, no table code, no
/// practice players).
@immutable
class KeptGame {
  const KeptGame({required this.day, required this.me, required this.friends});

  /// A game after midnight still belongs to the evening before.
  static const _evenings = Duration(hours: 6);

  /// [outcome] on the phone of [me]. Null while the game still runs, for a
  /// phone that did not play it, and for a game with practice players only.
  static KeptGame? of(
    GameOutcome outcome, {
    required GamePhase phase,
    required int me,
    required DateTime now,
  }) {
    if (phase != GamePhase.results) return null;
    final friends = [
      for (final p in outcome.result.players)
        if (!outcome.practice.contains(int.parse(p.id)))
          KeptFriend(
            id: int.parse(p.id),
            name: p.displayName,
            dealt: p.originalRole.name,
            ended: p.finalRole.name,
            vote: int.tryParse(p.voteTargetId ?? ''),
            hanged: p.isEliminated,
            won: p.isWinner,
          ),
    ];
    if (friends.length < 2 || !friends.any((f) => f.id == me)) return null;
    final evening = now.subtract(_evenings);
    return KeptGame(
      day: DateTime(evening.year, evening.month, evening.day),
      me: me,
      friends: friends,
    );
  }

  /// What [toJson] wrote; null for anything else (another build's, or cut).
  static KeptGame? fromJson(String text) {
    try {
      final data = jsonDecode(text) as Map<String, dynamic>;
      return KeptGame(
        day: DateTime.parse(data['day'] as String),
        me: data['me'] as int,
        friends: [
          for (final f
              in (data['friends'] as List).cast<Map<String, dynamic>>())
            KeptFriend(
              id: f['id'] as int,
              name: f['name'] as String,
              dealt: f['dealt'] as String,
              ended: f['ended'] as String,
              vote: f['vote'] as int?,
              hanged: f['hanged'] as bool,
              won: f['won'] as bool,
            ),
        ],
      );
    } catch (_) {
      return null;
    }
  }

  /// The evening it was played.
  final DateTime day;

  /// Whose phone this is, among [friends].
  final int me;
  final List<KeptFriend> friends;

  String toJson() => jsonEncode({
    'day': day.toIso8601String().substring(0, 10),
    'me': me,
    'friends': [
      for (final f in friends)
        {
          'id': f.id,
          'name': f.name,
          'dealt': f.dealt,
          'ended': f.ended,
          'vote': f.vote,
          'hanged': f.hanged,
          'won': f.won,
        },
    ],
  });
}

@immutable
class KeptFriend {
  const KeptFriend({
    required this.id,
    required this.name,
    required this.dealt,
    required this.ended,
    required this.vote,
    required this.hanged,
    required this.won,
  });

  /// The server's number: the same friend only with the same [name] too.
  final int id;
  final String name;
  final String dealt;
  final String ended;
  final int? vote;
  final bool hanged;
  final bool won;
}
