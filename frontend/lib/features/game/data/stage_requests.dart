import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../design_system/night/choose_prompt.dart';
import '../../../design_system/night/night_pick.dart';
import '../domain/stage_progress.dart';

export '../../../design_system/night/night_pick.dart' show ChooseAnswer;

/// What became of any stage-scoped request (choose, ready, vote, the host's
/// advance / end talk / reveal): the same outcomes as the board's
/// [ChooseAnswer], read the same way ([ChooseAnswer.fromStatus]):
/// - `taken` (2xx);
/// - `already` (`409 already_chosen`): the server already has it; the caller
///   fetches `/me/`;
/// - `stale` (any other 409: `wrong_stage`, `vote_locked`, `stale_request`):
///   it came too late and nothing was stored; not an error, the caller
///   fetches `/me/`;
/// - `refused` (any other 4xx): the server took nothing;
/// - `notSent` (no answer, or a 5xx): it may not have arrived.
///
/// Only the server's answer is ever one of these: a phone that declines a
/// tap itself says so differently (`TapOutcome`).
typedef StageAnswer = ChooseAnswer;

/// The answer to a request that failed with [error].
StageAnswer stageAnswerOf(DioException error) {
  final status = error.response?.statusCode;
  final body = error.response?.data;
  return status == null
      ? ChooseAnswer.notSent
      : ChooseAnswer.fromStatus(
          status,
          code: body is Map ? body['code'] : null,
        );
}

/// A stage request's answer and, when it was taken, the server's body (a
/// pick and a ready echo what they stored).
@immutable
class StageReply {
  const StageReply(this.answer, {this.body, this.newest, bool? reached})
    : reached = reached ?? answer != ChooseAnswer.notSent;

  /// A private socket reply has the same status and JSON as the HTTP view.
  factory StageReply.fromResponse(int status, Map<String, dynamic>? body) {
    final answer = ChooseAnswer.fromStatus(status, code: body?['code']);
    final newest = body?['code'] == 'stale_request' ? (body?['newest']) : null;
    return StageReply(
      answer,
      body: answer == ChooseAnswer.taken ? body : null,
      newest: newest is int ? newest : null,
      reached: true,
    );
  }

  final StageAnswer answer;
  final Map<String, dynamic>? body;

  /// The server answered, if only with an error of its own (a 5xx).
  final bool reached;

  /// `409 stale_request`: the newest tap time (`asked`) the server holds for
  /// this player, above the one sent (contract, section 9).
  final int? newest;

  /// A taken choose's own part, when the server sends it (contract, section
  /// 5): this phone's `night_results` as `/me/` lists them now (a result
  /// settled at the choose among them) and its prompt's `chooses_left`. Null
  /// from an older server, whose answer is only its status: then the phone
  /// reads `/me/` as before.
  ChooseLearned? get learned {
    final results = body?['night_results'];
    final left = body?['chooses_left'];
    if (results is! List || left is! int) return null;
    if (!results.every((entry) => entry is Map<String, dynamic>)) return null;
    return (results: results.cast<Map<String, dynamic>>(), choosesLeft: left);
  }
}

/// What a taken choose answered for this phone alone ([StageReply.learned]).
typedef ChooseLearned = ({List<Map<String, dynamic>> results, int choosesLeft});

/// A request the outbox can hold and send again exactly as it was first
/// made (a "Try again" never changes what was asked).
@immutable
sealed class StageRequest {
  const StageRequest();

  /// The stage it names (null: not stage-bound, the results ack).
  String? get stage;

  Map<String, Object?> toJson();
}

/// Both transports send the same route suffix and body. Copies keep the
/// original phone time even when they go over a different transport.
extension StageCommand on StageRequest {
  String get socketLabel => 'game socket $kind';

  String get kind => switch (this) {
    ChooseRequest() || PickRequest() => 'action',
    ReadyRequest() => 'ready',
    VoteRequest() => 'vote',
    AckRequest() => 'night-results/seen',
  };

  Map<String, Object?> body(int? asked) => {...toJson(), 'asked': ?asked};
}

/// `POST /onuw/games/<id>/action/`: one `choose`,
/// built from the prompt it answers so it always names that prompt's stage.
final class ChooseRequest extends StageRequest {
  const ChooseRequest._(this.stage, this.turn, this.chosen, this.picks);

  /// The [picks], in tap order, for [prompt] as the server last sent it.
  factory ChooseRequest.of(ChoosePrompt prompt, List<NightPick> picks) {
    if (picks.length > prompt.maxPicks) {
      throw ArgumentError.value(picks, 'picks', 'more than the prompt takes');
    }
    return ChooseRequest._(
      prompt.stage,
      prompt.turn,
      prompt.chosen,
      List.unmodifiable(picks),
    );
  }

  @override
  final String stage;

  /// Which turn of the stage it is ([ChoosePrompt.turn]).
  final int turn;

  /// The answered prompt's `chosen` (as the server last sent it). Required
  /// by the server: lower than its count, it is a resend of a choose already
  /// taken (answered alike, nothing stored); after a lost answer, a `/me/`
  /// whose prompt says more than this means it landed.
  final int chosen;
  final List<NightPick> picks;

  @override
  Map<String, Object?> toJson() => {
    'action_type': 'choose',
    'picks': [for (final pick in picks) pick.toJson()],
    'stage': stage,
    'chosen': chosen,
  };
}

/// The same address, a `pick`: the cards as they stand after a tap, whole or
/// not, for the turn's end to take if nothing is confirmed. The one asked last
/// stands (contract, section 9).
final class PickRequest extends StageRequest {
  PickRequest.of(ChoosePrompt prompt, List<NightPick> picks)
    : stage = prompt.stage,
      chosen = prompt.chosen,
      picks = List.unmodifiable(picks);

  @override
  final String stage;

  final int chosen;
  final List<NightPick> picks;

  @override
  Map<String, Object?> toJson() => {
    'action_type': 'pick',
    'picks': [for (final pick in picks) pick.toJson()],
    'stage': stage,
    'chosen': chosen,
  };

  @override
  bool operator ==(Object other) =>
      other is PickRequest &&
      other.stage == stage &&
      other.chosen == chosen &&
      listEquals(other.picks, picks);

  @override
  int get hashCode => Object.hash(stage, chosen, Object.hashAll(picks));
}

/// `POST .../ready/`: "I've looked at my card" (the look, true only) or
/// "ready to vote" (the talk, a toggle).
final class ReadyRequest extends StageRequest {
  const ReadyRequest(this.stage, {required this.ready});

  @override
  final String stage;
  final bool ready;

  @override
  Map<String, Object?> toJson() => {'ready': ready, 'stage': stage};

  @override
  bool operator ==(Object other) =>
      other is ReadyRequest && other.stage == stage && other.ready == ready;

  @override
  int get hashCode => Object.hash(stage, ready);
}

/// `POST .../vote/`: a pick (`lock: false`) or giving the vote (`lock: true`,
/// which also moves a vote already given). Giving carries the target, so a
/// lost pick can never give the wrong name.
final class VoteRequest extends StageRequest {
  const VoteRequest(this.stage, {required this.targetId, required this.lock});

  @override
  final String stage;

  /// The player; null for no one.
  final int? targetId;
  final bool lock;

  /// A successful response must describe this exact tap. An omitted
  /// target is not a vote for no one. Validate progress before the outbox
  /// stops retrying, so a broken count cannot strand a confirmed tap.
  bool accepts(Map<String, dynamic>? body, {required bool viaSocket}) {
    // Older HTTP servers answered a lock with just its status. Negotiated
    // action sockets have always echoed the exact target.
    if (!viaSocket &&
        lock &&
        body?.length == 1 &&
        body?['status'] == 'submitted') {
      return true;
    }
    if (body == null ||
        !body.containsKey('target_player_id') ||
        body['target_player_id'] != targetId) {
      return false;
    }
    if (!lock) {
      return body['status'] == 'picked' &&
          !body.containsKey('locked') &&
          !body.containsKey('progress');
    }
    if (body['status'] != 'submitted' || body['locked'] != true) return false;
    if (!body.containsKey('progress')) return true;
    final progress = body['progress'];
    if (progress is! Map<String, dynamic>) return false;
    try {
      return StageProgress.fromJson(progress).stage == ProgressStage.vote;
    } on FormatException {
      return false;
    } on TypeError {
      return false;
    }
  }

  @override
  Map<String, Object?> toJson() => {
    'target_player_id': targetId,
    'lock': lock,
    'stage': stage,
  };

  @override
  bool operator ==(Object other) =>
      other is VoteRequest &&
      other.stage == stage &&
      other.targetId == targetId &&
      other.lock == lock;

  @override
  int get hashCode => Object.hash(stage, targetId, lock);
}

/// `POST .../night-results/seen/`: the first [seen] night results were
/// shown (the server keeps the highest count).
final class AckRequest extends StageRequest {
  const AckRequest(this.seen);

  final int seen;

  @override
  String? get stage => null;

  @override
  Map<String, Object?> toJson() => {'seen': seen};

  @override
  bool operator ==(Object other) => other is AckRequest && other.seen == seen;

  @override
  int get hashCode => seen.hashCode;
}
