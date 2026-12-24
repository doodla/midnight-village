import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../design_system/faces/face_content.dart' show serverRole;
import '../../../design_system/models/game_result.dart';
import '../../../design_system/models/role.dart';
import '../../../design_system/night/night_pick.dart';
import 'night_timeline.dart';

/// `GET /onuw/games/<id>/results/` (the same under both night protocols):
/// the result as the results screens draw it, the table in seat order, and
/// the night's timeline.
@immutable
class GameOutcome {
  const GameOutcome._({
    required this.result,
    required this.seats,
    required this.timeline,
    required this.marks,
    required this.practice,
    required String body,
  }) : _body = body;

  factory GameOutcome.fromJson(Map<String, dynamic> data) {
    final timeline = data['night_timeline'] as Map<String, dynamic>?;
    return GameOutcome._(
      result: gameResultFromServer(data),
      seats: NightSeat.seatsOf(data),
      timeline: timeline == null ? null : NightTimeline.fromJson(timeline),
      marks: EndMarks.fromResults(data),
      practice: {
        for (final p in (data['players'] as List).cast<Map<String, dynamic>>())
          if (p['practice'] == true) p['player_id'] as int,
      },
      body: jsonEncode(EndMarks.without(data)),
    );
  }

  /// The body it was read from, less the marks: two outcomes are the same
  /// when their results are. The same results fetched again change nothing,
  /// and a mark or a leave is no new result, so the board is not laid again.
  final String _body;

  /// Who wants another game and who has left: as the body said, then as the
  /// game's socket told ([withMarks]).
  final EndMarks marks;

  /// The same results with [next] for their marks.
  GameOutcome withMarks(EndMarks next) => GameOutcome._(
    result: result,
    seats: seats,
    timeline: timeline,
    marks: next,
    practice: practice,
    body: _body,
  );

  @override
  bool operator ==(Object other) =>
      other is GameOutcome && other._body == _body;

  @override
  int get hashCode => _body.hashCode;

  final GameResult result;

  /// The practice players among them.
  final Set<int> practice;

  /// Everyone who played, in seat order, with their tokens.
  final List<NightSeat> seats;

  /// Null when the server could not build it (an old game): the rest of the
  /// results still show.
  final NightTimeline? timeline;
}

/// The end board's live marks (contract, section 7, "The end board's
/// marks"): the players whose "Play again" mark is on ([again]) and those no
/// longer at the table ([left]). Public, the same on every phone.
@immutable
class EndMarks {
  const EndMarks({this.again = const {}, this.left = const {}});

  static const none = EndMarks();

  /// Each results player's `again` and `left` (none from an older server).
  factory EndMarks.fromResults(Map<String, dynamic> data) {
    final players = (data['players'] as List).cast<Map<String, dynamic>>();
    return EndMarks(
      again: {
        for (final p in players)
          if (p['again'] == true) p['player_id'] as int,
      },
      left: {
        for (final p in players)
          if (p['left'] == true) p['player_id'] as int,
      },
    );
  }

  /// [data] without the marks' keys: what the result itself is.
  static Map<String, dynamic> without(Map<String, dynamic> data) => {
    ...data,
    'players': [
      for (final p in (data['players'] as List).cast<Map<String, dynamic>>())
        {...p}
          ..remove('again')
          ..remove('left'),
    ],
  };

  final Set<int> again;
  final Set<int> left;

  /// [id]'s mark shows: on, and still at the table.
  bool marked(int id) => again.contains(id) && !left.contains(id);

  bool gone(int id) => left.contains(id);

  EndMarks withAgain(int id, bool on) => EndMarks(
    again: on ? {...again, id} : ({...again}..remove(id)),
    left: left,
  );

  EndMarks withLeft(int id) => EndMarks(again: again, left: {...left, id});

  @override
  bool operator ==(Object other) =>
      other is EndMarks &&
      setEquals(other.again, again) &&
      setEquals(other.left, left);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(again),
    Object.hashAllUnordered(left),
  );
}

/// The results body as a [GameResult]: the one results parser, used by
/// [GameOutcome]. Vote targets are
/// named from the results' own players list.
GameResult gameResultFromServer(Map<String, dynamic> data) {
  final players = (data['players'] as List).cast<Map<String, dynamic>>();
  final names = {
    for (final p in players) '${p['player_id']}': p['display_name'] as String,
  };
  return GameResult(
    winningTeams: [
      for (final t in data['winning_teams'] as List) teamFromServer(t),
    ],
    players: [
      for (final p in players)
        PlayerResult(
          id: '${p['player_id'] as int}',
          displayName: p['display_name'] as String,
          originalRole: serverRole(p['original_role']),
          finalRole: serverRole(p['final_role']),
          team: teamFromServer(p['team']),
          isEliminated: p['is_eliminated'] as bool,
          isWinner: switch (p['outcome']) {
            'win' => true,
            'lose' => false,
            final other => throw FormatException('Unknown outcome', other),
          },
          voteTargetId: (p['vote_target_id'] as int?)?.toString(),
          voteTargetName: names[(p['vote_target_id'] as int?)?.toString()],
          votedNoOne: p['voted_no_one'] as bool,
          eliminationReason: _eliminationFromServer(
            p['elimination_reason'] as String?,
          ),
        ),
    ],
    reason: data['reason'] as String,
    centerCards: [for (final r in data['center_cards'] as List) serverRole(r)],
  );
}

/// A player's `team` (`neutral` for the Tanner) or a winning team (`tanner`).
TeamId teamFromServer(Object? team) => switch (team) {
  'werewolf' => TeamId.werewolf,
  'village' => TeamId.village,
  'neutral' || 'tanner' => TeamId.independent,
  _ => throw FormatException('Unknown team', team),
};

/// Null for a player who was not eliminated.
EliminationReason? _eliminationFromServer(String? reason) => switch (reason) {
  null => null,
  'vote' => EliminationReason.vote,
  'hunter_chain' => EliminationReason.hunterChain,
  _ => throw FormatException('Unknown elimination reason', reason),
};
