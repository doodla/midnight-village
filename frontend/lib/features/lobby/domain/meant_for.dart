import 'package:flutter/foundation.dart';

/// What a Leave or a Play again was tapped on, as this phone knew it at the
/// tap. Every copy of the tap carries it, so one held up on a bad line does
/// nothing at a table that has dealt since (409 `game_dealt`), nor to a later
/// stay at it (400 `not_in_lobby`).
///
/// What the phone does not know is left out, which is not null: null says it
/// knew the player was in no game there.
@immutable
class MeantFor {
  const MeantFor.after(this._gameId, {this.joinedAt}) : _knowsGame = true;
  const MeantFor.unknownGame({this.joinedAt})
    : _gameId = null,
      _knowsGame = false;

  final bool _knowsGame;
  final String? _gameId;

  /// When this player sat down there, in the server's own characters.
  final String? joinedAt;

  Map<String, Object?> get playAgainBody => {
    if (_knowsGame) 'after_game': _gameId,
  };

  Map<String, Object?> get leaveBody => {
    ...playAgainBody,
    'joined_at': ?joinedAt,
  };

  @override
  bool operator ==(Object other) =>
      other is MeantFor &&
      other._knowsGame == _knowsGame &&
      other._gameId == _gameId &&
      other.joinedAt == joinedAt;

  @override
  int get hashCode => Object.hash(_knowsGame, _gameId, joinedAt);

  @override
  String toString() => 'MeantFor($leaveBody)';
}
