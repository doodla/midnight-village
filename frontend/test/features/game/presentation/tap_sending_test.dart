import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/features/game/data/stage_requests.dart';
import 'package:midnight_village/features/game/presentation/outbox.dart';
import 'package:midnight_village/features/game/presentation/tap_sending.dart';

import '../../../helpers/contract/contract_samples.dart';

// One tap, sent until the server has it: when it goes again, and when it is
// lost. No server and no clock of the machine's.

const _timing = HealTiming();
const _taken = StageReply(ChooseAnswer.taken);
const _noAnswer = StageReply(ChooseAnswer.notSent);
const _serverError = StageReply(ChooseAnswer.notSent, reached: true);

/// A tap and the copies of it that are out.
class _Tap {
  _Tap(this.time, {StageRequest? request, List<StageRequest> older = const []})
    : request = request ?? const ReadyRequest('talk.1', ready: true) {
    sending = TapSending(
      id: 1,
      request: this.request,
      timing: _timing,
      unanswered: older,
      post: () {
        sentAt.add(time.elapsed);
        final reply = Completer<StageReply>();
        out.add(reply);
        return reply.future;
      },
      onAnswer: answers.add,
      onLost: lost.add,
      onStuck: () => stuck++,
    );
  }

  final FakeAsync time;
  final StageRequest request;
  late final TapSending sending;
  final sentAt = <Duration>[];
  final out = <Completer<StageReply>>[];
  final answers = <StageReply>[];
  final lost = <bool>[];
  int stuck = 0;

  void start() {
    sending.start();
    time.flushMicrotasks();
  }

  void answer(int copy, StageReply reply) {
    out[copy].complete(reply);
    time.flushMicrotasks();
  }
}

void main() {
  void tapped(
    String name,
    void Function(_Tap tap, FakeAsync time) body, {
    StageRequest? request,
    List<StageRequest> older = const [],
  }) => test(
    name,
    () => fakeAsync((time) {
      final tap = _Tap(time, request: request, older: older)..start();
      body(tap, time);
      if (tap.answers.isEmpty) {
        tap.sending.drop(DeclineReason.notThisStage);
      }
      final sent = tap.sentAt.length;
      time.elapse(const Duration(minutes: 5));
      expect(tap.sentAt, hasLength(sent), reason: 'nothing goes after its end');
      expect(time.pendingTimers, isEmpty);
    }),
  );

  tapped('back on a network: it goes again at once, though the first sending '
      'still hangs; the late first answer changes nothing', (tap, time) {
    time.elapse(const Duration(milliseconds: 300));
    tap.sending.lineIsBack(sure: true);
    expect(tap.sentAt.last, const Duration(milliseconds: 300));
    tap.answer(1, _taken);
    expect(tap.answers, [_taken]);
    tap.answer(0, _taken);
    expect(tap.answers, hasLength(1));
    expect(tap.lost, isEmpty);
  });

  tapped('an answer to an older copy is the answer', (tap, time) {
    tap.sending.lineIsBack(sure: true);
    tap.answer(0, _taken);
    expect(tap.answers, [_taken]);
  });

  tapped('no sign at all: it goes again on the backoff, and is not lost by '
      'one failure', (tap, time) {
    tap.answer(0, _noAnswer);
    expect(tap.lost, isEmpty);
    time.elapse(_timing.retryAfter(0));
    expect(tap.sentAt, hasLength(2));
    tap.answer(1, _noAnswer);
    time.elapse(_timing.retryAfter(1));
    expect(tap.sentAt, hasLength(3));
    tap.answer(2, _taken);
    expect(tap.answers, [_taken]);
  });

  tapped('lost after lostAfter without an answer, and still sent again: it '
      'lands by itself', (tap, time) {
    time.elapse(_timing.lostAfter - const Duration(milliseconds: 1));
    expect(tap.lost, isEmpty);
    time.elapse(const Duration(milliseconds: 1));
    expect(tap.lost, [true]);
    expect(
      tap.sending.outcome,
      completion(const Answered(ChooseAnswer.notSent)),
    );
    tap.answer(0, _noAnswer);
    time.elapse(_timing.maxRetry);
    expect(tap.sentAt.length, greaterThan(1));
    tap.answer(tap.out.length - 1, _taken);
    expect(tap.answers, [_taken]);
  });

  tapped('lost once the sending after the line is back failed too; the next '
      'sign makes it "sending" again', (tap, time) {
    tap.answer(0, _noAnswer);
    tap.sending.lineIsBack(sure: true);
    expect(tap.lost, isEmpty);
    tap.answer(1, _noAnswer);
    expect(tap.lost, [true]);
    tap.sending.lineIsBack(sure: true);
    expect(tap.lost, [true, false]);
  });

  tapped('"Try again" goes at once and counts as sending from the tap on; its '
      'outcome is the new sending\'s', (tap, time) {
    time.elapse(_timing.lostAfter);
    final again = tap.sending.tryAgain();
    expect(tap.lost, [true, false]);
    expect(tap.sentAt.last, _timing.lostAfter);
    expect(again, completion(const Answered(ChooseAnswer.taken)));
    tap.answer(1, _taken);
  });

  tapped('a socket that opens does not double a tap just made, unless it '
      'stays unanswered', (tap, time) {
    time.elapse(const Duration(milliseconds: 100));
    tap.sending.lineIsBack(sure: false);
    expect(tap.sentAt, hasLength(1));
    time.elapse(_timing.doubtAfter);
    expect(tap.sentAt, hasLength(2));
    expect(tap.sentAt.last, _timing.doubtAfter);
  });

  tapped('a busy table: event after event brings one more copy, not one each', (
    tap,
    time,
  ) {
    for (var i = 0; i < 80; i++) {
      tap.sending.heard();
      time.elapse(const Duration(milliseconds: 100));
    }
    expect(tap.sentAt, hasLength(2));
  });

  tapped('a server that answers with errors gets the backoff, not a copy per '
      'event', (tap, time) {
    for (var i = 0; i < 40; i++) {
      if (!tap.out.last.isCompleted) {
        tap.answer(tap.out.length - 1, _serverError);
      }
      tap.sending.heard();
      time.elapse(const Duration(milliseconds: 100));
    }
    expect(tap.sentAt, hasLength(lessThanOrEqualTo(4)));
    expect(tap.lost, [true]);
  });

  tapped('stuck once its newest sending failed or aged: a tap behind it need '
      'not wait', (tap, time) {
    expect(tap.sending.stuck, isFalse);
    time.elapse(_timing.doubtAfter);
    expect(tap.sending.stuck, isTrue);
    expect(tap.stuck, 1);
  });

  tapped('a read that shows it stored ends it', (tap, time) {
    tap.answer(0, _noAnswer);
    expect(tap.sending.outcome, completion(const Landed()));
    tap.sending.landed();
    final sent = tap.sentAt.length;
    time.elapse(const Duration(minutes: 1));
    expect(tap.sentAt, hasLength(sent));
  });

  test('an older tap without an answer may undo a ready or a pick, never a '
      'given vote', () {
    fakeAsync((time) {
      bool undone(StageRequest request, StageRequest older) =>
          _Tap(time, request: request, older: [older]).sending.mayBeUndone;
      const pick = VoteRequest('vote.1', targetId: 2, lock: false);
      const given = VoteRequest('vote.1', targetId: 3, lock: true);
      expect(undone(given, pick), isFalse);
      expect(undone(pick, pick), isTrue);
      expect(undone(given, given), isTrue);
      expect(
        undone(
          const ReadyRequest('talk.1', ready: false),
          const ReadyRequest('talk.1', ready: true),
        ),
        isTrue,
      );
    });
  });

  for (var seed = 0; seed < 40; seed++) {
    test('any order of failures, signs and hanging lines, seed $seed: answered '
        'once, and once the line stays up it lands within a backoff', () {
      final random = Random(seed);
      fakeAsync((time) {
        final tap = _Tap(time)..start();
        for (var i = 0; i < 30; i++) {
          switch (random.nextInt(5)) {
            case 0:
              final open = [
                for (final (n, c) in tap.out.indexed)
                  if (!c.isCompleted) n,
              ];
              if (open.isNotEmpty) {
                tap.answer(open[random.nextInt(open.length)], _noAnswer);
              }
            case 1:
              tap.sending.lineIsBack(sure: random.nextBool());
            case 2:
              tap.sending.heard();
            case _:
              time.elapse(Duration(milliseconds: random.nextInt(4000)));
          }
        }
        for (final copy in tap.out.where((c) => !c.isCompleted).toList()) {
          copy.complete(_noAnswer);
        }
        time
          ..flushMicrotasks()
          ..elapse(_timing.maxRetry);
        expect(tap.out.last.isCompleted, isFalse, reason: 'one is out');
        tap.answer(tap.out.length - 1, _taken);
        expect(tap.answers, [_taken]);
        final sent = tap.sentAt.length;
        time.elapse(const Duration(minutes: 5));
        expect(tap.sentAt, hasLength(sent));
        expect(time.pendingTimers, isEmpty);
      });
    });
  }

  // A phone forgotten on the night board, for hours.
  group('a tapped card nobody comes back to', () {
    final pick = PickRequest.of(
      ChoosePrompt.fromMe(
        ContractSamples.map('http/game/me_choose_prompt_seer'),
      ),
      const [CenterPick(0)],
    );
    const hours = Duration(hours: 6);

    tapped('no answer at all: it is sent no more once it would have been '
        'called lost, and no timer is left', (tap, time) {
      for (var copy = 0; time.elapsed < _timing.lostAfter; copy++) {
        tap.answer(copy, _noAnswer);
        time.elapse(_timing.retryAfter(copy));
        if (tap.out.length <= copy + 1) break;
      }
      for (final copy in tap.out.where((copy) => !copy.isCompleted)) {
        copy.complete(_noAnswer);
      }
      time.flushMicrotasks();
      time.elapse(_timing.maxRetry);
      for (final copy in tap.out.where((copy) => !copy.isCompleted)) {
        copy.complete(_noAnswer);
      }
      time.flushMicrotasks();
      final sent = tap.sentAt.length;
      time.elapse(hours);
      expect(tap.sentAt, hasLength(sent));
      expect(sent, lessThan(8));
      expect(time.pendingTimers, isEmpty);
    }, request: pick);

    tapped('the server heard every 5 s while the tap hangs: not one copy for '
        'each', (tap, time) {
      for (var i = 0; i < hours.inSeconds ~/ 5; i++) {
        time.elapse(const Duration(seconds: 5));
        tap.sending.heard();
        time.flushMicrotasks();
      }
      expect(tap.sentAt.length, lessThan(5));
    }, request: pick);

    tapped('errors of the server end the backoff; the next time it is heard '
        'one more copy goes, and lands', (tap, time) {
      for (var i = 0; i < 3; i++) {
        tap.answer(i, _serverError);
        time.elapse(_timing.retryAfter(i));
      }
      time.elapse(const Duration(minutes: 1));
      expect(tap.sentAt, hasLength(3), reason: 'no timer sends it');
      tap.sending.heard();
      time.flushMicrotasks();
      expect(tap.sentAt, hasLength(4));
      tap.answer(3, _taken);
      expect(tap.answers, [_taken]);
    }, request: pick);

    tapped('no answer for a while, then the server heard: one more copy goes, '
        'and lands', (tap, time) {
      while (!tap.sending.wasLost) {
        if (!tap.out.last.isCompleted) {
          tap.answer(tap.out.length - 1, _noAnswer);
        }
        time.elapse(const Duration(milliseconds: 500));
      }
      // The retry already set when it was lost is the last by a timer.
      time.elapse(const Duration(minutes: 1));
      if (!tap.out.last.isCompleted) {
        tap.answer(tap.out.length - 1, _noAnswer);
      }
      final sent = tap.sentAt.length;
      time.elapse(const Duration(minutes: 1));
      expect(tap.sentAt, hasLength(sent), reason: 'no timer sends it');
      tap.sending.heard();
      time.flushMicrotasks();
      expect(tap.sentAt, hasLength(sent + 1));
      tap.answer(sent, _taken);
      expect(tap.answers, [_taken]);
    }, request: pick);

    tapped('a server heard every 5 s that fails every copy: a bounded number, '
        'then none', (tap, time) {
      for (var i = 0; i < hours.inSeconds ~/ 5; i++) {
        if (!tap.out.last.isCompleted) {
          tap.answer(tap.out.length - 1, _serverError);
        }
        time.elapse(const Duration(seconds: 5));
        tap.sending.heard();
        time.flushMicrotasks();
      }
      expect(tap.sentAt, hasLength(TapSending.mostPicks));
    }, request: pick);

    tapped('the line coming and going all night: a bounded number of copies, '
        'then none', (tap, time) {
      for (var i = 0; i < hours.inMinutes; i++) {
        for (final copy in tap.out.where((copy) => !copy.isCompleted)) {
          copy.complete(_noAnswer);
        }
        time.elapse(const Duration(minutes: 1));
        tap.sending.lineIsBack(sure: true);
        time.flushMicrotasks();
      }
      expect(tap.sentAt.length, TapSending.mostPicks);
    }, request: pick);

    tapped('the line back after a long silence: it goes again', (tap, time) {
      time.elapse(const Duration(minutes: 2));
      final sent = tap.sentAt.length;
      tap.sending.lineIsBack(sure: true);
      time.flushMicrotasks();
      expect(tap.sentAt, hasLength(sent + 1));
      tap.answer(sent, _taken);
      expect(tap.answers, [_taken]);
    }, request: pick);
  });
}
