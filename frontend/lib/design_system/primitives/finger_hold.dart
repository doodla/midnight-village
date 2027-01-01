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
/// A finger that really is still down has no such event: its hold is taken
/// once a lift has had its turn ([LiftFirst]). A move or lift stamped past
/// the hold ends the wait at once.
class FingerTimedLongPress extends LongPressGestureRecognizer {
  FingerTimedLongPress({required super.duration, super.debugOwner});

  static const quiet = LiftFirst.quiet;
  static const liftFrames = LiftFirst.liftFrames;

  Duration? _landed;
  var _accepted = false;

  /// The deadline's own timer has run.
  var _timeUp = false;

  late final _lift = LiftFirst(_holdIfStillDown);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (state == GestureRecognizerState.ready) {
      _landed = event.timeStamp;
      _accepted = false;
      _lift.wait(deadline!);
    }
    super.addAllowedPointer(event);
  }

  /// The timer alone never takes a hold ([LiftFirst] does).
  @override
  void didExceedDeadline() {
    _timeUp = true;
    if (_inTheTimer && !_accepted) _hold();
  }

  /// A lift handled meanwhile made it a tap and stopped the tracking.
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
      if (held >= deadline! || (_timeUp && held == Duration.zero)) {
        _hold();
      }
    }
    super.handleEvent(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _lift.cancel();
    _landed = null;
    _timeUp = false;
    _accepted = false;
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  void dispose() {
    _lift.cancel();
    super.dispose();
  }
}

/// When a hold is taken ([take]), for every hold in the app. A finger still
/// down and a lift the page has not been handed yet look the same: a browser
/// busy drawing keeps the lift back, and hands over a timer first (`just
/// tap-hold`). So a hold is taken only once the page has been free for
/// [quiet], time in which it can take what the browser kept back: the last
/// [quiet] before the hold's own time, so a page that keeps up never waits.
/// Blocked in it (the press itself drawn by a slow phone, a socket event
/// rebuilding), it listens again, [liftFrames] times at most. Time, not
/// frames: on a slow phone a few frames are seconds, and the finger is gone
/// before the card opens. The hold is then taken at the start of the next
/// frame, the last moment to let a lift in, and draws in that frame. Whoever
/// is told of the lift first calls [cancel].
class LiftFirst {
  LiftFirst(this.take);

  /// How long the page is free before a hold is taken. 24 ms was too short: a
  /// lift of 80 ms still came after it (Chrome, a role card's press drawn in
  /// 280 ms).
  static const quiet = Duration(milliseconds: 40);

  /// How many times it listens at most, each blocked one about a frame long:
  /// so a real hold there shows at most this many frames late.
  static const liftFrames = 4;

  final void Function() take;

  /// The frame callback that takes the hold.
  int? _nextFrame;

  /// Listening for a lift the browser kept back.
  Timer? _listening;

  /// Taken in the frame being drawn: the page was free until it began.
  var _justTaken = false;

  /// The finger has landed: its hold is reached in [hold].
  void wait(Duration hold) {
    cancel();
    _listening = Timer(hold - quiet, () => _listen(liftFrames));
  }

  /// [take] once more, for who comes to a hold already waited for: a wait
  /// under way goes on, and one that ended earlier says nothing of now.
  void again() {
    if (_nextFrame != null || _listening != null) return;
    _justTaken ? _takeNextFrame() : _listen(liftFrames);
  }

  void _listen(int times) {
    final since = GestureBinding.instance.samplingClock.stopwatch()..start();
    _listening = Timer(quiet, () {
      _listening = null;
      final free = since.elapsed - quiet <= _displayFrame();
      free || times <= 1 ? _takeNextFrame() : _listen(times - 1);
    });
  }

  void _takeNextFrame() {
    _nextFrame = SchedulerBinding.instance.scheduleFrameCallback((_) {
      _nextFrame = null;
      _justTaken = true;
      SchedulerBinding.instance.addPostFrameCallback((_) => _justTaken = false);
      take();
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
