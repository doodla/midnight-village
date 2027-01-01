import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/host/host_change.dart';
import 'game_me.dart';
import 'game_outcome.dart';
import 'stage_progress.dart';

/// A game socket event as a phone reads it.
///
/// The rule that keeps a restarted phone on the right screen: an event never
/// carries state of its own into the app. It either names a stage that `/me/`
/// shows ([RefetchEvent]: read it again unless the `/me/` held is already
/// there), or carries what `/me/` (or the player list, the results) also
/// holds, in the same absolute form, so applying it twice, late, or never,
/// and then fetching, ends in the same state:
/// - [OwnViewEvent]: this phone's own `/me/`, whole, as a stage opens, sent
///   to this player alone;
/// - [BeatEvent]: the table's token on the socket's heartbeat (read when the
///   phone holds less);
/// - [ProgressEvent]: `/me/`'s `progress` counts;
/// - [PresenceEvent]: the player list's `connected` flag (not on any screen
///   decision);
/// - [HostEvent]: `/me/`'s `host_id` (the event's names are for the notice);
/// - [MarkEvent]: the results body's `again` and `left`.
///
/// [KnockEvent] alone is in no read: it is a sign for now, and one that is
/// missed is over.
@immutable
sealed class GameEvent {
  const GameEvent();

  /// A socket message (a map, or its JSON text). Anything that is not an
  /// object with a `type` is [IgnoredEvent]: the server never sends one, and
  /// the next fetch is the truth anyway.
  factory GameEvent.parse(Object? message) {
    final decoded = message is String ? _decode(message) : message;
    if (decoded is! Map) return const IgnoredEvent(null);
    final event = decoded.cast<String, dynamic>();
    final type = event['type'];
    return switch (type) {
      'actions' || 'action_reply' => ActionFrame(event),
      'progress' => ProgressEvent(StageProgress.fromJson(event)),
      'player_presence' => PresenceEvent(
        event['player_id'] as int,
        connected: event['connected'] as bool,
      ),
      'host_changed' => HostEvent(HostChange.fromEvent(event)),
      'me' => OwnViewEvent(
        GameMe.fromJson((event['me'] as Map).cast<String, dynamic>()),
      ),
      // A window opened, the phase moved, the votes are out, the game is
      // over: what this phone sees next is in `/me/`, never in the event,
      // which names only the stage it opens; the end also brings the results
      // (`data.results`, public then and the same for everyone).
      'night_window' => RefetchEvent(
        type as String,
        place: GameMe.placeOf(GamePhase.night, event['window'] as int),
      ),
      'phase_change' => RefetchEvent(
        type as String,
        place: GameMe.placeOf(GamePhase.fromServer(event['phase']), 0),
      ),
      'vote_reveal' => RefetchEvent(
        type as String,
        place: GameMe.placeOf(GamePhase.results, 0),
      ),
      'game_results' => RefetchEvent(
        type as String,
        place: GameMe.placeOf(GamePhase.results, 0),
        results: switch ((event['data'] as Map?)?['results']) {
          final Map<dynamic, dynamic> results => GameOutcome.fromJson(
            results.cast<String, dynamic>(),
          ),
          _ => null,
        },
      ),
      'play_again' => const TableMovedEvent(),
      'again_mark' => MarkEvent(
        event['player_id'] as int,
        again: event['again'] as bool,
      ),
      'player_left' => MarkEvent(event['player_id'] as int, left: true),
      'knock' => KnockEvent(event['player_id'] as int),
      // Read tolerantly: a token this app cannot read (an older server's
      // none, a phase it does not know) is no token, never a read; the
      // socket heard the frame all the same.
      'beat' => switch ((
        GamePhase.tryFromServer(event['phase']),
        event['window'],
      )) {
        (final GamePhase phase, final int window) => BeatEvent(
          place: GameMe.placeOf(phase, window),
          phase: phase,
          movedOn: event['moved_on'] == true,
        ),
        _ => const BeatEvent(),
      },
      final other => IgnoredEvent(other is String ? other : null),
    };
  }

  static Object? _decode(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }
}

/// Private transport messages, never changes to the table.
final class ActionFrame extends GameEvent {
  const ActionFrame(this.data);
  final Map<String, dynamic> data;
}

/// The socket's heartbeat frame, with the table's token: where the game is
/// ([place], from `phase` and `window`, the same for every seat) and whether
/// its table has [movedOn] (play again, or a later deal). A phone holding less
/// reads once: so a frame lost on a socket that stays alive costs one read.
/// [place] is null from an older server (a beat with no token).
final class BeatEvent extends GameEvent {
  const BeatEvent({this.place, this.phase, this.movedOn = false});

  final int? place;
  final GamePhase? phase;
  final bool movedOn;
}

/// A stage opened that `/me/` shows: fetch it, unless the `/me/` held is
/// already at that stage or past it ([GameMe.place]: the server sends each
/// player's own view of the stage just before this event).
final class RefetchEvent extends GameEvent {
  const RefetchEvent(this.type, {required this.place, this.results});

  final String type;

  /// The place of the stage it opens ([GameMe.placeOf]).
  final int place;

  /// `game_results` only: the results (`GET .../results/`'s body), when the
  /// server sends them with it; null from an older server.
  final GameOutcome? results;
}

/// This phone's own `/me/` as a stage opens (`me`, sent to this player's own
/// group only).
final class OwnViewEvent extends GameEvent {
  const OwnViewEvent(this.me);

  final GameMe me;
}

/// The table went back to waiting (`play_again`): where this phone is now
/// is `/me/table/`'s answer.
final class TableMovedEvent extends GameEvent {
  const TableMovedEvent();
}

/// The end board's marks moved (`again_mark`, `player_left`): a player's
/// "Play again" mark set or cleared, or a player gone from the table.
final class MarkEvent extends GameEvent {
  const MarkEvent(this.playerId, {this.again, this.left = false});

  final int playerId;

  /// The mark's value; null for a leave.
  final bool? again;
  final bool left;

  EndMarks on(EndMarks marks) => switch ((left, again)) {
    (true, _) => marks.withLeft(playerId),
    (false, final bool mark) => marks.withAgain(playerId, mark),
    _ => marks,
  };
}

/// New counts for a stage.
final class ProgressEvent extends GameEvent {
  const ProgressEvent(this.progress);

  final StageProgress progress;
}

/// A phone joined or dropped.
final class PresenceEvent extends GameEvent {
  const PresenceEvent(this.playerId, {required this.connected});

  final int playerId;
  final bool connected;
}

/// The table knocked for the last player it waits for; not who knocked.
final class KnockEvent extends GameEvent {
  const KnockEvent(this.playerId);

  final int playerId;
}

/// The host role moved.
final class HostEvent extends GameEvent {
  const HostEvent(this.change);

  final HostChange change;
}

/// A type this phone does nothing with (a type added later: consumers drop
/// unknown types, so does the app).
final class IgnoredEvent extends GameEvent {
  const IgnoredEvent(this.type);

  final String? type;
}
