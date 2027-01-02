import 'package:flutter/foundation.dart';

import '../data/game_service.dart';
import '../domain/game_me.dart';

/// The kinds of tap this phone sends during a game. Each is a lane of the
/// [Outbox]: at most one request of a kind in flight, in tap order.
///
/// A lock replaces pending picks immediately. The server rejects a pick
/// that arrives after a lock. A tapped card ([pick]) and Choose have a lane
/// each: Choose waits for none, and takes the place of all of them.
enum OutboxLane { choose, pick, vote, ready, ack }

/// Where a request is.
enum Leg {
  /// Waiting behind the one in flight (the latest tap of its kind).
  queued,

  /// Sent, no answer yet (it goes again by itself, `TapSending`).
  inFlight,

  /// Lost: no answer came, it may not have arrived ("Try again"). It still
  /// goes again by itself.
  unsent,

  /// The server has it: still shown until a `/me/` fetched after the answer
  /// comes back, so an older `/me/` cannot undo the tap.
  confirming,

  /// Answered, and not stored ([ChooseAnswer.stale]; a tapped card refused, or
  /// dropped by a Choose): not sent again, and still the tap shown until a
  /// `/me/` fetched after the answer says what the server has.
  notStored;

  /// The server has answered it.
  bool get answered => this == confirming || this == notStored;
}

/// How far this phone's latest tap of a lane has come, for the screens
/// ([LiveGame.tapOf]).
enum TapState {
  /// Nothing tapped in this stage (and turn) that a `/me/` does not hold.
  none,

  /// On its way: from the tap on, and again from every new sending.
  sending,

  /// No answer came, though it was sent again: "Try again".
  lost,

  /// The server has it; a `/me/` read after its answer turns it to [none].
  landed,

  /// The server answered without storing it; a `/me/` read after its answer
  /// turns it to [none].
  notStored,
}

/// One tap's request in the [Outbox].
@immutable
class OutboxItem {
  const OutboxItem({
    required this.id,
    required this.lane,
    required this.key,
    required this.request,
    required this.leg,
    this.asked,
    this.confirmAfter = 0,
    this.learned,
  });

  final int id;
  final OutboxLane lane;

  /// The stage (and, for a choose, the turn) it belongs to: when `/me/` is
  /// past it, the item is gone, whatever its leg ([Outbox.afterFetch]).
  final String key;

  /// The request as first made: every copy is exactly this.
  final StageRequest request;

  /// When it was tapped, for a pick, a ready or a vote ([GameService.send]).
  final int? asked;
  final Leg leg;

  /// Once [Leg.answered]: the first `/me/` fetch number sent after the
  /// answer. A fetch from then on shows the server's own state.
  final int confirmAfter;

  /// A taken choose's answer: this phone's `night_results` as the server
  /// listed them right after storing it (a result settled at the choose
  /// among them). Shown with the tap ([Outbox.on]) until a `/me/` fetched
  /// after the answer lists them itself; null for every other tap, and for a
  /// choose an older server answered with its status alone.
  final List<Map<String, dynamic>>? learned;

  OutboxItem copyWith({
    Leg? leg,
    int? confirmAfter,
    List<Map<String, dynamic>>? learned,
  }) => OutboxItem(
    id: id,
    lane: lane,
    key: key,
    request: request,
    leg: leg ?? this.leg,
    asked: asked,
    confirmAfter: confirmAfter ?? this.confirmAfter,
    learned: learned ?? this.learned,
  );

  /// The same tap ([id]: its [request] is the one made then) at the same
  /// place.
  @override
  bool operator ==(Object other) =>
      other is OutboxItem &&
      other.id == id &&
      other.lane == lane &&
      other.key == key &&
      other.leg == leg &&
      other.confirmAfter == confirmAfter;

  @override
  int get hashCode => Object.hash(id, lane, key, leg, confirmAfter);
}

/// The key a [lane]'s taps belong to in [me]: the stage; for a choose or a
/// pick, the stage and the prompt's turn (the Doppelganger's follow-up is a
/// new turn of the same stage); for the results ack, the game.
String? laneKey(OutboxLane lane, GameMe me) => switch (lane) {
  OutboxLane.choose || OutboxLane.pick => switch (me.prompt) {
    null => null,
    final prompt => '${prompt.stage}#${prompt.turn}',
  },
  OutboxLane.vote || OutboxLane.ready => me.stage,
  OutboxLane.ack => me.gameId,
};

/// What this phone has tapped that `/me/` may not show yet, by lane: the
/// one request per lane sent and not yet settled ([Leg]), and the latest tap
/// queued behind it. A confirming one stays underneath a newer tap that takes
/// its place, until a `/me/` shows it. What the screens show of this phone's
/// taps is derived from it ([on]); nothing else holds tap state.
@immutable
class Outbox {
  const Outbox._(this._current, this._queued, this._beneath);

  static const empty = Outbox._({}, {}, {});

  final Map<OutboxLane, OutboxItem> _current;
  final Map<OutboxLane, OutboxItem> _queued;
  final Map<OutboxLane, OutboxItem> _beneath;

  /// The request sent last ([Leg]).
  OutboxItem? current(OutboxLane lane) => _current[lane];

  /// The latest tap waiting behind it.
  OutboxItem? queued(OutboxLane lane) => _queued[lane];

  /// The answered tap under it that no `/me/` has shown yet.
  OutboxItem? beneath(OutboxLane lane) => _beneath[lane];

  /// The tap shown for [lane]: the latest one.
  OutboxItem? shown(OutboxLane lane) => _queued[lane] ?? _current[lane];

  /// Lanes whose request got no answer.
  Set<OutboxLane> get unsent => {
    for (final item in _current.values)
      if (item.leg == Leg.unsent) item.lane,
  };

  /// A tap that is not settled: waiting, in flight or unsent. (One that was
  /// answered and only waits for `/me/` to show it is settled.)
  bool get hasTapsOnTheWay =>
      _queued.isNotEmpty || _current.values.any((item) => !item.leg.answered);

  Outbox withCurrent(OutboxItem item) {
    final lane = item.lane;
    final before = _current[lane];
    return Outbox._(
      {..._current, lane: item},
      _queued,
      item.leg == Leg.confirming
          ? ({..._beneath}..remove(lane))
          : before != null &&
                before.id != item.id &&
                before.leg == Leg.confirming
          ? {..._beneath, lane: before}
          : _beneath,
    );
  }

  Outbox withQueued(OutboxItem item) =>
      Outbox._(_current, {..._queued, item.lane: item}, _beneath);

  /// The tap of [lane] is gone; the answered one under it shows again.
  Outbox withoutCurrent(OutboxLane lane) => Outbox._(
    {
      for (final e in _current.entries)
        if (e.key != lane) e.key: e.value,
      lane: ?_beneath[lane],
    },
    _queued,
    {..._beneath}..remove(lane),
  );

  Outbox without(OutboxLane lane) => Outbox._(
    {..._current}..remove(lane),
    {..._queued}..remove(lane),
    {..._beneath}..remove(lane),
  );

  Outbox withoutQueued(OutboxLane lane) =>
      Outbox._(_current, {..._queued}..remove(lane), _beneath);

  /// After the `/me/` [me] of fetch number [fetch] is applied: a tap of a
  /// stage or turn that has ended is gone (queued, in flight or unsent: a
  /// "Try again" dies with its stage), and an answered one is gone once a
  /// fetch sent after its answer shows the server's own state.
  Outbox afterFetch(GameMe me, int fetch) {
    bool keep(OutboxItem item) =>
        item.key == laneKey(item.lane, me) &&
        !(item.leg.answered && fetch >= item.confirmAfter);
    Map<OutboxLane, OutboxItem> kept(Map<OutboxLane, OutboxItem> items) => {
      for (final e in items.entries)
        if (keep(e.value)) e.key: e.value,
    };
    return Outbox._(kept(_current), kept(_queued), kept(_beneath));
  }

  /// How far the latest tap of [lane] has come, in [server]'s stage (and
  /// turn).
  TapState stateOf(OutboxLane lane, GameMe server) {
    final item = shown(lane);
    if (item == null || item.key != laneKey(lane, server)) return TapState.none;
    return switch (item.leg) {
      Leg.queued || Leg.inFlight => TapState.sending,
      Leg.unsent => TapState.lost,
      Leg.confirming => TapState.landed,
      Leg.notStored => TapState.notStored,
    };
  }

  /// [server] with this phone's taps on it, each only for its own stage
  /// (and turn).
  GameMe on(GameMe server) => _with(_with(server, beneath), shown);

  /// [on], with a ready or a vote only once the server has it.
  GameMe settledOn(GameMe server) => _with(
    server,
    (lane) => switch (lane) {
      OutboxLane.ready || OutboxLane.vote => switch (current(lane)) {
        final item? when item.leg == Leg.confirming => item,
        _ => beneath(lane),
      },
      OutboxLane.choose || OutboxLane.pick || OutboxLane.ack => shown(lane),
    },
  );

  static GameMe _with(GameMe server, OutboxItem? Function(OutboxLane) of) {
    var me = server;
    for (final lane in OutboxLane.values) {
      final item = of(lane);
      if (item == null || item.key != laneKey(lane, server)) continue;
      me = switch (item.request) {
        ChooseRequest() => switch (item.learned) {
          null => me.withChosen(),
          final results => me.withChosen().withNightResults(results),
        },
        PickRequest(:final picks) => me.withPicks(picks),
        ReadyRequest(:final ready) => me.withReady(ready),
        VoteRequest(:final targetId, :final lock) => me.withVote(
          MyVote.local(targetId, locked: lock),
        ),
        AckRequest(:final seen) => me.withSeen(seen),
      };
    }
    return me;
  }

  /// The same taps where they were: a fetch that ends none of them leaves
  /// the outbox as it was ([afterFetch]), and redraws nothing.
  @override
  bool operator ==(Object other) =>
      other is Outbox &&
      mapEquals(other._current, _current) &&
      mapEquals(other._queued, _queued) &&
      mapEquals(other._beneath, _beneath);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(_current.values),
    Object.hashAllUnordered(_queued.values),
    Object.hashAllUnordered(_beneath.values),
  );
}

/// What became of a tap.
@immutable
sealed class TapOutcome {
  const TapOutcome();

  /// For the night board's `onChoose`, which reads a [ChooseAnswer]: the
  /// server's answer as it is; a tap this phone did not send changes
  /// nothing on the board (`stale`'s meaning there); a choose found to have
  /// landed is `taken`.
  ChooseAnswer get forBoard => switch (this) {
    Answered(:final answer) => answer,
    Landed() => ChooseAnswer.taken,
    Queued() || Declined() => ChooseAnswer.stale,
  };
}

/// The server answered.
final class Answered extends TapOutcome {
  const Answered(this.answer);

  final StageAnswer answer;

  @override
  bool operator ==(Object other) => other is Answered && other.answer == answer;

  @override
  int get hashCode => answer.hashCode;
}

/// A `/me/` showed the tap stored before any answer to it came: it is not
/// sent again.
final class Landed extends TapOutcome {
  const Landed();
}

/// Waiting behind the request of its kind in flight; goes out after it.
final class Queued extends TapOutcome {
  const Queued();
}

/// Not sent: this phone has nothing to send for it (nothing went out).
final class Declined extends TapOutcome {
  const Declined(this.reason);

  final DeclineReason reason;
}

enum DeclineReason {
  /// This turn's choose is in flight or chosen: never twice.
  alreadyChosen,

  /// The tap names a stage `/me/` is not in, or one that takes no such tap.
  notThisStage,

  /// The vote is given: a pick is not sent, only another given vote.
  locked,

  /// Looking at your card cannot be taken back.
  lookIsFinal,

  /// It asks for what is already shown.
  unchanged,

  /// "Try again" with nothing unsent.
  nothingToRetry,

  /// It waited for its next sending when a newer tap of its lane took its
  /// place.
  replaced,
}
