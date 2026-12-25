import 'package:flutter/foundation.dart';

import '../skin/art_set.dart';

/// One seat at the table: what the night board draws a card for. The same
/// list on every phone, read from the server's `players`. It is the app's
/// player model (`GameMe.seats`): public table identity only.
@immutable
class NightSeat {
  const NightSeat._({
    required this.id,
    required this.name,
    required this.seat,
    this.token,
  });

  /// One entry of `/me/`'s `players` (every players list carries
  /// `token` and `seat`; a token this app does not know is drawn plain).
  factory NightSeat.fromPlayer(Map<String, dynamic> player) => NightSeat._(
    id: player['player_id'] as int,
    name: player['display_name'] as String,
    seat: player['seat'] as int,
    token: TokenId.fromServer(player['token'] as String),
  );

  /// Everyone at the table in `/me/` [me], in seat order.
  static List<NightSeat> seatsOf(Map<String, dynamic> me) {
    final players = (me['players'] as List).cast<Map<String, dynamic>>()
      ..sort((a, b) => (a['seat'] as int).compareTo(b['seat'] as int));
    return [for (final player in players) NightSeat.fromPlayer(player)];
  }

  final int id;
  final String name;

  /// The seat number (join order, from 0).
  final int seat;
  final TokenId? token;
}

/// One pick on the night board, in the order tapped: another player's card,
/// a center card, or the player's own. The phone never decides what a pick
/// means; the server reads the picks for the player's prompt
/// (first-time play spec, "How the server reads a choose").
@immutable
sealed class NightPick {
  const NightPick();

  /// A pick as [toJson] sends it and the player's own `/me/` gives it back.
  factory NightPick.fromJson(Map<String, dynamic> json) => switch (json) {
    {'player_id': final int id} => PlayerPick(id),
    {'center_index': final int index} => CenterPick(index),
    {'self': true} => const SelfPick(),
    _ => throw FormatException('Not a pick', json),
  };

  /// The pick as `POST .../action/ {"action_type": "choose", "picks": [...]}`
  /// sends it.
  Map<String, Object> toJson();
}

final class PlayerPick extends NightPick {
  const PlayerPick(this.playerId);

  final int playerId;

  @override
  Map<String, Object> toJson() => {'player_id': playerId};

  @override
  bool operator ==(Object other) =>
      other is PlayerPick && other.playerId == playerId;

  @override
  int get hashCode => playerId.hashCode;

  @override
  String toString() => 'PlayerPick($playerId)';
}

final class CenterPick extends NightPick {
  const CenterPick(this.index);

  /// 0 Left, 1 Middle, 2 Right.
  final int index;

  @override
  Map<String, Object> toJson() => {'center_index': index};

  @override
  bool operator ==(Object other) => other is CenterPick && other.index == index;

  @override
  int get hashCode => index.hashCode;

  @override
  String toString() => 'CenterPick($index)';
}

final class SelfPick extends NightPick {
  const SelfPick();

  @override
  Map<String, Object> toJson() => {'self': true};

  @override
  bool operator ==(Object other) => other is SelfPick;

  @override
  int get hashCode => 0;

  @override
  String toString() => 'SelfPick()';
}

/// What a turn of the night did, as this player's own report tells it.
@immutable
class NightMove {
  const NightMove(this.verb, this.places);

  final NightVerb verb;

  /// The cards it was done with, "You" first when the player's own is one.
  final List<NightPick> places;

  @override
  bool operator ==(Object other) =>
      other is NightMove &&
      other.verb == verb &&
      listEquals(other.places, places);

  @override
  int get hashCode => Object.hash(verb, Object.hashAll(places));

  @override
  String toString() => 'NightMove(${verb.name}, $places)';
}

enum NightVerb { looked, swapped }

/// How far this turn's choose has come: all the night board knows of it.
enum ChooseState {
  /// Not pressed, or refused: the board can be chosen on.
  none,

  /// On its way.
  sending,

  /// No answer came. It is still sent by itself; "Try again" sends it now.
  lost,

  /// The server has it.
  landed,

  /// Answered, and not stored ([ChooseAnswer.stale]): what the server has
  /// instead is being read.
  notStored,
}

/// What became of a choose, from the server's answer (or its absence).
enum ChooseAnswer {
  /// `200`: the server has the picks.
  taken,

  /// `409 already_chosen`: the server already has this turn's choose. The
  /// caller fetches `/me/` again.
  already,

  /// Any other `409` (`wrong_stage`): what it was for has moved on, and the
  /// server stored nothing. Nothing to retry; the caller fetches `/me/`
  /// again.
  stale,

  /// Any other `4xx`: the server took nothing.
  refused,

  /// No answer (the network failed, or the server did): the picks may not
  /// have arrived.
  notSent;

  /// The answer to a choose that came back with [status] and, refused, the
  /// body's [code].
  static ChooseAnswer fromStatus(int status, {Object? code}) =>
      switch (status) {
        >= 200 && < 300 => taken,
        409 => code == 'already_chosen' ? already : stale,
        >= 400 && < 500 => refused,
        _ => notSent,
      };
}
