import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';

/// How long a finger has been on the glass, by the pointer events' own
/// times (when the finger landed and when it moved or lifted), not by when
/// the app got round to handling them. Zero when the times cannot say (a
/// synthesised event with no time, or times out of order).
Duration fingerTime(Duration down, Duration now) =>
    now > down ? now - down : Duration.zero;

/// A long press timed from the finger: what every hold in the app is (a
/// secret held, a role card held, a stepper's words held).
///
/// The stock recognizer starts its [deadline] timer when the app handles the
/// finger's landing. On a busy phone (frames of half a second and more) the
/// landing and the lift are handled one after the other, the timer never
/// fires in between, and a hold of a second and a half is taken for a tap.
/// This one also reads the events' own times: a move or the lift that comes
/// at least [deadline] after the landing makes it a long press first (the
/// tap competing for the finger loses), then the event is handled as usual.
/// A finger that really is still down gets the timer, and the hold is
/// taken at the start of the next frame, not in the timer itself: a browser
/// busy drawing hands the app a lift it kept back after the timer, so the
/// lift is let in before the hold is decided, and by its own time it is a
/// tap. The hold draws in that frame, as it would have.
/// A page that was blocked across the deadline (its timer ran more than a
/// display frame late: a long frame, a socket event rebuilding) gets the
/// lift from Chrome only once it is free again (`just tap-hold`, the busy
/// rows): there the hold listens for [quiet], time in which the page can take
/// what the browser kept back. Time, not frames: on a slow phone a few frames
/// are seconds, and the finger is gone before the card opens. If the page was
/// blocked again meanwhile it listens again, [liftFrames] times at most. A
/// move or lift stamped past the hold ends the wait at once; a page that
/// keeps up never waits.
class FingerTimedLongPress extends LongPressGestureRecognizer {
  FingerTimedLongPress({required super.duration, super.debugOwner});

  static const quiet = LiftFirst.quiet;
  static const liftFrames = LiftFirst.liftFrames;

  Duration? _landed;
  var _accepted = false;

  /// Since the landing was handled, on the gestures' clock (the test's in a
  /// test): when the timer runs, how late it ran.
  Stopwatch? _sinceLanding;

  late final _lift = LiftFirst(_holdIfStillDown);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (state == GestureRecognizerState.ready) {
      _landed = event.timeStamp;
      _accepted = false;
      _sinceLanding = GestureBinding.instance.samplingClock.stopwatch()
        ..start();
    }
    super.addAllowedPointer(event);
  }

  @override
  void didExceedDeadline() {
    if (_accepted || _lift.waiting) return;
    if (_inTheTimer) return _hold();
    final ran = _sinceLanding?.elapsed;
    _lift.wait(late: ran == null ? Duration.zero : ran - deadline!);
  }

  /// A lift handled since the timer made it a tap and stopped the tracking.
  void _holdIfStillDown() {
    if (state == GestureRecognizerState.possible) _hold();
  }

  void _hold() {
    _lift.cancel();
    _accepted = true;
    super.didExceedDeadline();
  }

  @override
  void handleEvent(PointerEvent event) {
    final landed = _landed;
    if (!_accepted &&
        landed != null &&
        state == GestureRecognizerState.possible &&
        event.pointer == primaryPointer &&
        (event is PointerUpEvent || event is PointerMoveEvent)) {
      final held = fingerTime(landed, event.timeStamp);
      // Past the hold by the finger's own times; or the timer has run and
      // the times cannot say (events with none), so it decides, as before.
      if (held >= deadline! || (_lift.waiting && held == Duration.zero)) {
        _hold();
      }
    }
    super.handleEvent(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _lift.cancel();
    _landed = null;
    _sinceLanding = null;
    _accepted = false;
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  void dispose() {
    _lift.cancel();
    super.dispose();
  }
}

/// A hold whose timer has run, taken ([take]) once a lift the browser kept
/// back has had its turn ([FingerTimedLongPress] says why): whoever is told of
/// the lift first calls [cancel].
class LiftFirst {
  LiftFirst(this.take);

  /// How long a page blocked across the deadline listens for a lift. No quick
  /// tap opened a card with 16 ms, 40 ms or 80 ms (Chrome, 1x and 4x slowed).
  static const quiet = Duration(milliseconds: 40);

  /// How many times it listens at most, each blocked one about a frame long:
  /// so a real hold there shows at most this many frames late.
  static const liftFrames = 4;

  final void Function() take;

  int? _nextFrame;
  Timer? _listening;

  bool get waiting => _nextFrame != null || _listening != null;

  /// [late]: how long after the hold was reached its timer ran.
  void wait({required Duration late}) {
    if (late > _displayFrame()) return _listen(liftFrames);
    _nextFrame = SchedulerBinding.instance.scheduleFrameCallback((_) {
      _nextFrame = null;
      take();
    });
  }

  void _listen(int times) {
    final since = GestureBinding.instance.samplingClock.stopwatch()..start();
    _listening = Timer(quiet, () {
      _listening = null;
      final free = since.elapsed - quiet <= _displayFrame();
      free || times <= 1 ? take() : _listen(times - 1);
    });
  }

  void cancel() {
    if (_nextFrame case final id?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    }
    _nextFrame = null;
    _listening?.cancel();
    _listening = null;
  }
}

/// On only in the browser check's recorded break (`tool/tap_hold/`): a build
/// with `--dart-define=tap_hold_break=true` takes a hold in its timer itself,
/// as the stock recognizer does, so a lift Chrome kept back starts the hold.
const _inTheTimer = bool.fromEnvironment('tap_hold_break');

/// One frame of the display the app is drawn on (60 Hz when it cannot say).
Duration _displayFrame() {
  final hz = SchedulerBinding
      .instance
      .platformDispatcher
      .displays
      .firstOrNull
      ?.refreshRate;
  return Duration(microseconds: 1000000 ~/ (hz != null && hz > 0 ? hz : 60));
}
