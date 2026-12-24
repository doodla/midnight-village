import 'package:flutter/foundation.dart';

/// The stages that count who is done: looking at your
/// card, ready to vote, locked in.
enum ProgressStage {
  look('look'),
  talk('talk'),
  vote('vote');

  const ProgressStage(this.server);

  /// The server's name for it.
  final String server;

  static ProgressStage fromServer(Object? name) =>
      values.where((s) => s.server == name).firstOrNull ??
      (throw FormatException('Unknown progress stage', name));
}

/// How many of the players still at the table are done with [stage], how
/// many are needed, who is not done yet ([pending]) and who left ([gone]).
/// Sent at the look, the talk and the vote only, where everyone does the
/// same thing, so who is pending tells no role (spec #405); the night sends
/// none.
///
/// The one parser for both places the server sends it: `/me/`'s `progress`
/// and the `progress` socket event. The event carries the same absolute
/// values, so applying it twice, or after a fetch, changes nothing.
@immutable
class StageProgress {
  const StageProgress._(
    this.stage,
    this.done,
    this.needed,
    this.pending,
    this.gone,
  );

  /// `{"stage", "done", "needed", "pending", "gone"}` (the event's `type` is
  /// ignored). No `pending` is a server from before #406, still up during a
  /// deploy: who is pending is unknown, not nobody. No `gone` is a server
  /// from before #409: nobody is drawn as left.
  factory StageProgress.fromJson(Map<String, dynamic> json) {
    final done = json['done'] as int;
    final needed = json['needed'] as int;
    if (done < 0 || needed < 0) {
      throw FormatException('Progress counts are never negative', json);
    }
    final pending = json['pending'];
    final gone = json['gone'];
    return StageProgress._(
      ProgressStage.fromServer(json['stage']),
      done,
      needed,
      pending == null ? null : List.unmodifiable((pending as List).cast<int>()),
      gone == null ? const [] : List.unmodifiable((gone as List).cast<int>()),
    );
  }

  /// The vote as it opens: nobody has voted.
  factory StageProgress.voteOpening({
    required int needed,
    required List<int>? pending,
    required List<int> gone,
  }) => StageProgress._(
    ProgressStage.vote,
    0,
    needed,
    pending == null ? null : List.unmodifiable(pending),
    gone,
  );

  final ProgressStage stage;
  final int done;
  final int needed;

  /// The player ids of everyone present who is not done yet, in seat order;
  /// null when the server did not say. A practice player is counted in
  /// [needed] but never named, so there can be fewer names than
  /// `needed - done`, or none.
  final List<int>? pending;

  /// The player ids of those who left past the grace period, in seat order,
  /// the same on every phone; out of [needed] and never in [pending].
  final List<int> gone;

  /// With [player] done or not, as this phone's own tap has it before the
  /// server counts it: the count moved by one (never below 0 or above
  /// [needed]), and [player] off [pending], or back on it at its place in
  /// [seatOrder]. Unknown names stay unknown.
  StageProgress marked(
    int player, {
    required bool done,
    required List<int> seatOrder,
  }) {
    final names = pending;
    final others = names?.where((id) => id != player).toList();
    if (others != null && !done) {
      others
        ..add(player)
        ..sort((a, b) => seatOrder.indexOf(a).compareTo(seatOrder.indexOf(b)));
    }
    return StageProgress._(
      stage,
      (this.done + (done ? 1 : -1)).clamp(0, needed),
      needed,
      others == null ? null : List.unmodifiable(others),
      gone,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is StageProgress &&
      other.stage == stage &&
      other.done == done &&
      other.needed == needed &&
      listEquals(other.pending, pending) &&
      listEquals(other.gone, gone);

  @override
  int get hashCode => Object.hash(
    stage,
    done,
    needed,
    Object.hashAll(pending ?? const []),
    Object.hashAll(gone),
  );

  @override
  String toString() =>
      'StageProgress(${stage.server}, $done of $needed, pending $pending, '
      'gone $gone)';
}
