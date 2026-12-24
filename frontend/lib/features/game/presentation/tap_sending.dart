import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/healing/healing.dart';
import '../data/stage_requests.dart';
import 'outbox.dart';

/// One tap being sent until the server has it: when it goes again, and when
/// the player is told it is lost. The same for every lane of the [Outbox].
///
/// It goes again at once when the line is back ([lineIsBack], [heard]), even
/// if a sending is still out (on a dead connection it hangs), else on
/// [HealTiming.retryAfter] after each sending that failed. The copies are one
/// request: the server takes them as one tap (contract, section 9).
///
/// Lost: a sending made after the line was back failed too, or nothing was
/// answered for [HealTiming.lostAfter]. It is still sent again then.
class TapSending {
  TapSending({
    required this.id,
    required this.request,
    required HealTiming timing,
    required Future<StageReply> Function() post,
    required void Function(StageReply) onAnswer,
    required void Function(bool lost) onLost,
    required void Function() onStuck,
    this.unanswered = const [],
  }) : _timing = timing,
       _post = post,
       _onAnswer = onAnswer,
       _onLost = onLost,
       _onStuck = onStuck;

  final int id;
  final StageRequest request;
  final HealTiming _timing;

  /// Sends it once more; [ChooseAnswer.notSent] when no usable answer came.
  final Future<StageReply> Function() _post;

  /// The server's answer, once; nothing is sent after it.
  final void Function(StageReply) _onAnswer;
  final void Function(bool lost) _onLost;

  /// It has become [stuck]: a tap waiting behind it may go.
  final void Function() _onStuck;

  /// Older taps of its lane that never had an answer: one may still reach the
  /// server.
  final List<StageRequest> unanswered;

  Completer<TapOutcome> _done = Completer();
  Timer? _youngTimer;
  Timer? _againTimer;
  Timer? _lostTimer;
  int _sent = 0;
  int _out = 0;
  int _failures = 0;
  bool _newestOut = false;
  bool _young = false;
  bool _owed = false;
  bool _onSign = false;
  bool _reached = false;
  bool _lost = false;
  bool _wasLost = false;
  bool _ended = false;

  /// What became of the tap: its answer, landed, or lost (it may land later).
  Future<TapOutcome> get outcome => _done.future;

  /// The player has been told it is lost, though it may be going again since.
  bool get wasLost => _wasLost;

  /// Its newest sending has failed, or has been out for
  /// [HealTiming.doubtAfter]: no reason for a newer tap to wait for it.
  bool get stuck => !_newestOut || !_young;

  /// Whether an older tap could still undo this one: then a read that shows
  /// what was tapped does not prove it landed. A pick after a given vote is
  /// refused by the server, so it never can.
  bool get mayBeUndone => unanswered.any(
    (older) => switch ((older, request)) {
      (VoteRequest(lock: false), VoteRequest(lock: true)) => false,
      _ => true,
    },
  );

  /// The first sending. [onSign]: the line has just come back.
  void start({bool onSign = false}) {
    _armLost();
    _send(onSign: onSign);
  }

  Future<TapOutcome> tryAgain() {
    lineIsBack(sure: true);
    return outcome;
  }

  /// The phone is on a network again, or its socket opened. [sure]: what was
  /// out is on a connection that is gone; else a sending just made gets
  /// [HealTiming.doubtAfter] to be answered first.
  void lineIsBack({required bool sure}) {
    if (_ended) return;
    _failures = 0;
    _armLost();
    _setLost(false);
    if (sure || stuck) {
      _send(onSign: true);
    } else {
      _owed = true;
    }
  }

  /// The server was heard (an event, or a read that left after the newest
  /// sending). A weaker sign, and a frequent one: it brings one more copy of
  /// a sending that hangs, never one while the server itself answers with
  /// errors.
  void heard() {
    if (_ended || (_newestOut ? _onSign : _reached)) return;
    if (_young) {
      _owed = true;
    } else {
      _send(onSign: true);
    }
  }

  /// A read shows it stored.
  void landed() {
    _end();
    _complete(const Landed());
  }

  /// Its stage or turn is over, a newer tap took its place, or the game is
  /// left: it is not sent again. What is still out says how it ended.
  void drop(DeclineReason reason) {
    _end();
    if (_out == 0) _complete(Declined(reason));
  }

  void _send({required bool onSign}) {
    _againTimer?.cancel();
    _youngTimer?.cancel();
    _owed = false;
    _onSign = onSign;
    _young = _newestOut = true;
    _out++;
    _youngTimer = Timer(_timing.doubtAfter, _aged);
    unawaited(_answerTo(++_sent));
  }

  Future<void> _answerTo(int number) async {
    StageReply reply;
    try {
      reply = await _post();
    } catch (error, stack) {
      Zone.current.handleUncaughtError(error, stack);
      reply = const StageReply(ChooseAnswer.notSent);
    }
    _out--;
    final answered = reply.answer != ChooseAnswer.notSent;
    if (_ended) {
      if (answered || _out == 0) _complete(Answered(reply.answer));
      return;
    }
    if (answered) {
      _end();
      _onAnswer(reply);
      _complete(Answered(reply.answer));
    } else if (number == _sent) {
      _failed(reached: reply.reached);
    }
  }

  void _failed({required bool reached}) {
    _newestOut = false;
    _onStuck();
    if (_ended) return;
    final lineWasUp = _onSign || (reached && _failures > 0);
    _reached = reached;
    _againTimer = Timer(
      _timing.retryAfter(_failures++),
      () => _send(onSign: false),
    );
    if (lineWasUp) _setLost(true);
  }

  void _aged() {
    _young = false;
    if (_owed) {
      _send(onSign: true);
    } else {
      _onStuck();
    }
  }

  void _armLost() {
    _lostTimer?.cancel();
    _lostTimer = Timer(_timing.lostAfter, () => _setLost(true));
  }

  void _setLost(bool lost) {
    if (lost == _lost) return;
    _lost = lost;
    if (lost) {
      _wasLost = true;
      _lostTimer?.cancel();
    } else {
      _done = Completer();
    }
    _onLost(lost);
    if (lost) _complete(const Answered(ChooseAnswer.notSent));
  }

  void _end() {
    _ended = true;
    _youngTimer?.cancel();
    _againTimer?.cancel();
    _lostTimer?.cancel();
  }

  void _complete(TapOutcome outcome) {
    if (!_done.isCompleted) _done.complete(outcome);
  }

  @visibleForTesting
  int get sent => _sent;
}
