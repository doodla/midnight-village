import 'dart:async';

import 'package:flutter/foundation.dart';

import '../healing/healing.dart';
import '../perf/perf.dart';

/// One tap in the count of lost taps ([PerfRecorder.tapLost]): one loss at
/// most, and one landing at most, only after its loss.
class CountedTap {
  CountedTap(this.kind);

  final PlayerTap kind;
  bool _lost = false;
  bool _landed = false;

  void lost() {
    if (_lost) return;
    _lost = true;
    Perf.recorder.tapLost(kind);
  }

  void landed() {
    if (!_lost || _landed) return;
    _landed = true;
    Perf.recorder.tapLanded(kind);
  }
}

/// One request of a player's tap, sent until the server has it: when it goes
/// again, and when the player is told it is lost. [R] is what one sending
/// brings, [O] what became of the tap. A game's taps are `TapSending`, the
/// table's own (Leave, Play again, Start) are `TableSendings`.
///
/// It goes again at once when the line is back ([lineIsBack], [heard]), even
/// if a sending is still out (on a dead connection it hangs), else on
/// [HealTiming.retryAfter] after each sending that failed.
///
/// Lost: a sending made after the line was back failed too, or nothing was
/// answered for [HealTiming.lostAfter], or one failed (or hung for
/// [HealTiming.doubtAfter]) while [offline]. It is still sent again then.
abstract class Resending<R, O> {
  Resending({
    required HealTiming timing,
    required Future<R> Function() post,
    required void Function(R) onAnswer,
    required void Function(bool lost) onLost,
    required void Function() onStuck,
    this.counted,
  }) : _timing = timing,
       _post = post,
       _onAnswer = onAnswer,
       _onLost = onLost,
       _onStuck = onStuck;

  final HealTiming _timing;

  final Future<R> Function() _post;

  /// The server's answer, once; nothing is sent after it.
  final void Function(R) _onAnswer;
  final void Function(bool lost) _onLost;

  final void Function() _onStuck;

  /// Null: its loss is not counted.
  @protected
  final CountedTap? counted;

  /// Whether [reply] is an answer: nothing is sent after it.
  @protected
  bool isAnswer(R reply);

  /// Whether [reply] says the server did what was tapped: a refusal is an
  /// answer, and no landing. Asked only of a [counted] tap.
  @protected
  bool isDone(R reply) => false;

  /// Whether the server was reached, if only to fail there (a 5xx).
  @protected
  bool wasReached(R reply);

  /// Whether a sending that ended with [reply], no answer, is made again on
  /// the backoff. If not, the tap is lost at once, until the line is back.
  @protected
  bool goesAgain(R reply) => true;

  /// It has no backoff left ([goesAgain] is false), so the server being heard
  /// brings a copy even after an error of the server's ([heard]).
  @protected
  bool get onlyWhenHeard => false;

  /// Can the first unanswered sending be repeated without a reconnect?
  @protected
  bool get retryOnSilence => false;

  /// Whether the sending about to leave goes over another transport than the
  /// rest (a game's socket). Asked once for each. One that fails is made
  /// again at once, one that hangs after [quickWait].
  @protected
  bool takesQuickWay() => false;

  @protected
  Duration get quickWait => _timing.doubtAfter;

  /// The sending that took the quick way has had no answer for [quickWait].
  @protected
  void quickWayHangs() {}

  @protected
  bool get quick => _quick;

  /// The phone itself says it is on no network: the player is told sooner. It
  /// goes again all the same.
  @protected
  bool get offline => false;

  /// What a sending that broke (a fault of the app's) brings.
  @protected
  R get broken;

  @protected
  O outcomeOf(R reply);

  @protected
  O get lostOutcome;

  /// Nothing is sent for it any more.
  @protected
  void ended() {}

  Completer<O> _done = Completer();
  Timer? _youngTimer;
  Timer? _againTimer;
  Timer? _lostTimer;
  int _sent = 0;
  int _out = 0;
  int _failures = 0;
  bool _newestOut = false;
  bool _young = false;
  bool _quick = false;
  bool _owed = false;
  bool _onSign = false;
  bool _reached = false;
  bool _lost = false;
  bool _wasLost = false;
  bool _last = false;
  bool _ended = false;

  /// What became of the tap, or that it is lost (it may land later).
  Future<O> get outcome => _done.future;

  /// The player is being told it is lost.
  bool get lost => _lost;

  /// The player has been told it is lost, though it may be going again since.
  bool get wasLost => _wasLost;

  /// Its newest sending has failed, or has been out for
  /// [HealTiming.doubtAfter].
  bool get stuck => !_newestOut || !_young;

  /// The first sending. [onSign]: the line has just come back.
  void start({bool onSign = false}) {
    _armLost();
    _send(onSign: onSign);
  }

  Future<O> tryAgain() {
    lineIsBack(sure: true);
    return outcome;
  }

  /// The phone is on a network again, or its socket opened. [sure]: what was
  /// out is on a connection that is gone; else a sending just made gets
  /// [HealTiming.doubtAfter] to be answered first.
  void lineIsBack({required bool sure}) {
    if (_ended || _last) return;
    _failures = 0;
    _armLost();
    _setLost(false);
    if (_ended) return;
    if (sure || stuck) {
      _send(onSign: true);
    } else {
      _owed = true;
    }
  }

  /// The server was heard (an event, or a read that left after the newest
  /// sending). A weaker sign, and a frequent one: it brings one more copy of
  /// a sending that hangs, never one while the server itself answers with
  /// errors, unless nothing else would bring it ([onlyWhenHeard]).
  void heard() {
    final enough = _newestOut ? _onSign : _reached && !onlyWhenHeard;
    if (_ended || _last || enough) return;
    if (_young) {
      _owed = true;
    } else {
      _send(onSign: true);
    }
  }

  /// No further sending is made. One still out counts; failing that, the tap
  /// is lost.
  void noMore() {
    if (_ended || _last) return;
    _last = true;
    _owed = false;
    _againTimer?.cancel();
    if (!_newestOut) _setLost(true);
    if (_out == 0) end();
  }

  /// It is known by other means what became of it: not sent again.
  @protected
  void settle(O outcome) {
    end();
    complete(outcome);
  }

  /// Not sent again; [outcome] unless a sending still out says how it ended.
  @protected
  void dropWith(O outcome) {
    end();
    if (_out == 0) complete(outcome);
  }

  void _send({required bool onSign}) {
    _againTimer?.cancel();
    _youngTimer?.cancel();
    _owed = false;
    _onSign = onSign;
    _young = _newestOut = true;
    _out++;
    _quick = takesQuickWay();
    _youngTimer = Timer(_quick ? quickWait : _timing.doubtAfter, _aged);
    unawaited(_answerTo(++_sent));
  }

  Future<void> _answerTo(int number) async {
    R reply;
    try {
      reply = await _post();
    } catch (error, stack) {
      Zone.current.handleUncaughtError(error, stack);
      reply = broken;
    }
    _out--;
    final answered = isAnswer(reply);
    if (counted case final tap? when isDone(reply)) tap.landed();
    if (_ended) {
      if (answered || _out == 0) complete(outcomeOf(reply));
      return;
    }
    if (answered) {
      end();
      _onAnswer(reply);
      complete(outcomeOf(reply));
    } else if (number == _sent) {
      _failed(reply);
    } else if (_last && _out == 0) {
      end();
    }
  }

  void _failed(R reply) {
    _newestOut = false;
    _onStuck();
    if (_ended) return;
    final reached = wasReached(reply);
    final again = !_last && goesAgain(reply);
    if (again && _quick) {
      _send(onSign: false);
      return;
    }
    final lineWasUp = _onSign || (reached && _failures > 0);
    _reached = reached;
    if (again) {
      _againTimer = Timer(
        _timing.retryAfter(_failures++),
        () => _send(onSign: false),
      );
    }
    if (lineWasUp || !again || offline) _setLost(true);
    if (_last && _out == 0) end();
  }

  void _aged() {
    _young = false;
    if (_quick) quickWayHangs();
    if (retryOnSilence && !offline) {
      // A queued vote replaces this one, even if a socket event also
      // asked for a retry. Only the first attempt, and one that took the
      // quick way, get a timer-only retry.
      _onStuck();
      if (!isLast && (_owed || _quick || _sent == 1)) _send(onSign: _owed);
    } else if (_owed) {
      // A queued tap takes this one's place here too.
      _onStuck();
      if (!isLast) _send(onSign: true);
    } else {
      _onStuck();
      if (offline) _setLost(true);
    }
  }

  void _armLost() {
    _lostTimer?.cancel();
    _lostTimer = Timer(_timing.lostAfter, () => _setLost(true));
  }

  void _setLost(bool lost) {
    if (lost == _lost || _ended) return;
    _lost = lost;
    if (lost) {
      _wasLost = true;
      counted?.lost();
      _lostTimer?.cancel();
    } else {
      _done = Completer();
    }
    _onLost(lost);
    if (lost) complete(lostOutcome);
  }

  @protected
  void end() {
    if (_ended) return;
    _ended = true;
    _youngTimer?.cancel();
    _againTimer?.cancel();
    _lostTimer?.cancel();
    ended();
  }

  @protected
  void complete(O outcome) {
    if (!_done.isCompleted) _done.complete(outcome);
  }

  /// No further sending is made ([noMore]), or it is over.
  bool get isLast => _last || _ended;

  int get sent => _sent;
}
