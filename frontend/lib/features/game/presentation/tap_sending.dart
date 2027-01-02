import '../../../core/healing/healing.dart';
import '../../../core/perf/perf.dart';
import '../../../core/requests/resending.dart';
import '../data/stage_requests.dart';
import 'outbox.dart';
import 'socket_actions.dart';

/// One tap in a game being sent until the server has it ([Resending]). The
/// same for every lane of the [Outbox]. The copies are one request: the
/// server takes them as one tap (contract, section 9).
class TapSending extends Resending<StageReply, TapOutcome> {
  TapSending({
    required this.id,
    required this.request,
    required super.timing,
    required super.post,
    required super.onAnswer,
    required super.onLost,
    required super.onStuck,
    TapSending? before,
    this.socket,
    this.unanswered = const [],
  }) : super(counted: _countedOf(request, before));

  /// What [request] counts as when it is lost, in the place of [before].
  static CountedTap? _countedOf(StageRequest request, TapSending? before) =>
      switch (request) {
        ChooseRequest() => CountedTap(PlayerTap.choose),
        // Nobody is told of a lost one: Choose says all of it again.
        PickRequest() => null,
        // A stored pick counts at the reveal, given or not: a pick and the
        // vote for the same name are one vote, lost or landed once.
        VoteRequest(:final stage, :final targetId) => switch (before) {
          TapSending(request: final VoteRequest older, :final counted)
              when older.stage == stage && older.targetId == targetId =>
            counted,
          _ => CountedTap(PlayerTap.vote),
        },
        ReadyRequest() => CountedTap(PlayerTap.ready),
        // With no results to have seen, every read would show it stored.
        AckRequest(seen: 0) => null,
        // Nobody is told of a lost ack: it counts when another tap of the
        // same line would say "Not sent.".
        AckRequest() => CountedTap(PlayerTap.ack),
      };

  final int id;
  final StageRequest request;

  /// How often one tapped card is sent at most: a table left open all night
  /// with the line coming and going stops asking.
  static const mostPicks = 20;

  bool get _spent => request is PickRequest && sent >= mostPicks;

  /// A tapped card the player would have been told is lost has no timer of its
  /// own any more: it rests while nothing is answered, and each sign of the
  /// server ([heard], [lineIsBack]) brings one more copy, [mostPicks] in all.
  @override
  bool get onlyWhenHeard => request is PickRequest && wasLost;

  @override
  bool goesAgain(StageReply reply) => !onlyWhenHeard && !_spent;

  @override
  void heard() {
    if (!_spent) super.heard();
  }

  @override
  void lineIsBack({required bool sure}) {
    if (!_spent) super.lineIsBack(sure: sure);
  }

  /// Older taps of its lane that never had an answer: one may still reach the
  /// server.
  final List<StageRequest> unanswered;

  /// Whether an older tap could still undo this one: then a read that shows
  /// what was tapped does not prove it landed. A pick after a given vote is
  /// refused by the server, so it never can.
  bool get mayBeUndone => unanswered.any(
    (older) => switch ((older, request)) {
      (VoteRequest(lock: false), VoteRequest(lock: true)) => false,
      _ => true,
    },
  );

  /// A read shows it stored.
  void landed() {
    stored();
    settle(const Landed());
  }

  /// A read shows it stored, and its turn over with it.
  void stored() => counted?.landed();

  /// Its stage or turn is over, a newer tap took its place, or the game is
  /// left: it is not sent again. What is still out says how it ended.
  void drop(DeclineReason reason) {
    _replaced = reason == DeclineReason.replaced;
    dropWith(Declined(reason));
  }

  // A vote can hang for 20 seconds on the web with no event to wake it.
  // Copies keep the stage and tap time, so a late one cannot move a newer vote.
  @override
  bool get retryOnSilence => request is VoteRequest || _offer != null;

  // Give a lock priority over a tentative pick. A missing pick may be
  // superseded by the player's confirmation before we need to replay it.
  @override
  Duration get quickWait {
    if (request case VoteRequest(:final lock)) {
      final limit = lock
          ? HealTiming.voteLockFallback
          : HealTiming.votePickFallback;
      if (limit < super.quickWait) return limit;
    }
    return super.quickWait;
  }

  /// Each connection that offers actions is given the tap once, up to
  /// [_mostOffers]: the ballot's own pings would otherwise dial a slow server
  /// again for as long as it is slow. The outbox owns fallback and timing, so
  /// a queued tap still takes precedence.
  final SocketActions? socket;
  static const _mostOffers = 3;
  int? _offer;
  int _offersUsed = 0;

  @override
  bool takesQuickWay() {
    final offer = socket?.offer;
    if (offer == null || offer == _offer || _offersUsed == _mostOffers) {
      return false;
    }
    _offer = offer;
    _offersUsed++;
    return true;
  }

  bool get viaSocket => quick;

  /// The line is checked as the HTTP copy leaves, once for each tap: a slow
  /// server is dialled again at most once for it.
  @override
  void quickWayHangs() {
    if (_checked) return;
    _checked = true;
    socket?.check(id);
  }

  bool _checked = false;
  bool _replaced = false;

  /// A vote's check goes on after HTTP has answered it: the ballot finds a
  /// dead line soon. So does that of a tap replaced before any answer.
  @override
  void ended() => request is VoteRequest || _replaced
      ? socket?.cancel(id)
      : socket?.settled(id);

  @override
  bool isAnswer(StageReply reply) => reply.answer != ChooseAnswer.notSent;

  @override
  bool isDone(StageReply reply) => reply.answer == ChooseAnswer.taken;

  @override
  bool wasReached(StageReply reply) => reply.reached;

  @override
  StageReply get broken => const StageReply(ChooseAnswer.notSent);

  @override
  TapOutcome outcomeOf(StageReply reply) => Answered(reply.answer);

  @override
  TapOutcome get lostOutcome => const Answered(ChooseAnswer.notSent);
}
