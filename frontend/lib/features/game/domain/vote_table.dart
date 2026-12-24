import 'package:flutter/foundation.dart';

import '../../../design_system/night/night_pick.dart';
import 'game_me.dart';
import 'stage_progress.dart';

/// What the vote (09) is drawn from: who sits at the table, whom this phone
/// may vote for, its own vote, and who is still to vote. `/me/` in the vote
/// ([GameMe]), or the vote as it will open ([VoteAhead]).
abstract interface class VoteTable {
  int get playerId;
  List<NightSeat> get seats;
  Set<int> get practiceIds;
  List<int>? get voteTargets;
  MyVote? get myVote;
  StageProgress? get progress;
}

/// The vote as it will open, known during the talk: the table's public
/// names alone, so it can be made ahead (`SceneSwitcher.ahead`). It has no
/// way to hold a card, a night or who is ready: it is the same whatever
/// this phone's secret is, and equal while the table is. Nobody has voted in
/// it.
@immutable
class VoteAhead implements VoteTable {
  VoteAhead.of(GameMe talk)
    : playerId = talk.playerId,
      gameId = talk.gameId,
      seats = talk.seats,
      practiceIds = talk.practiceIds,
      voteTargets = List.unmodifiable([
        for (final seat in talk.seats)
          if (seat.id != talk.playerId) seat.id,
      ]),
      progress = switch (talk.progress) {
        final progress? => StageProgress.voteOpening(
          needed: progress.needed,
          pending: progress.pending == null
              ? null
              : [
                  for (final seat in talk.seats)
                    if (!progress.gone.contains(seat.id) &&
                        !talk.practiceIds.contains(seat.id))
                      seat.id,
                ],
          gone: progress.gone,
        ),
        null => null,
      },
      myVote = null;

  VoteAhead._voted(VoteAhead opening, this.myVote)
    : playerId = opening.playerId,
      gameId = opening.gameId,
      seats = opening.seats,
      practiceIds = opening.practiceIds,
      voteTargets = opening.voteTargets,
      progress = opening.progress;

  /// With this phone's own [vote] on it, tapped as it opened.
  VoteAhead voted(MyVote vote) => VoteAhead._voted(this, vote);

  final String gameId;
  @override
  final int playerId;
  @override
  final List<NightSeat> seats;
  @override
  final Set<int> practiceIds;
  @override
  final List<int> voteTargets;
  @override
  final StageProgress? progress;
  @override
  final MyVote? myVote;

  List<Object?> get _names => [
    for (final seat in seats) (seat.id, seat.name, seat.seat, seat.token),
  ];

  @override
  bool operator ==(Object other) =>
      other is VoteAhead &&
      other.gameId == gameId &&
      other.playerId == playerId &&
      other.progress == progress &&
      other.myVote == myVote &&
      setEquals(other.practiceIds, practiceIds) &&
      listEquals(other._names, _names);

  @override
  int get hashCode =>
      Object.hash(gameId, playerId, progress, myVote, Object.hashAll(_names));
}
