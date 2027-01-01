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
/// A finger that really is still down has no such event, and a lift the page
/// has not been handed yet looks the same: a browser busy drawing keeps the
/// lift back, and hands over a timer first (`just tap-hold`). So a hold is
/// taken only once the page has been free for [quiet], time in which it can
/// take what the browser kept back: the last [quiet] before the deadline, so
/// a page that keeps up never waits. Blocked in it (the press itself drawn by
/// a slow phone, a socket event rebuilding), it listens again, [liftFrames]
/// times in all. Time, not frames: on a slow phone a few frames are seconds,
/// and the finger is gone before the card opens. The hold is then taken at the
/// start of the next frame, the last moment to let a lift in, and draws in
/// that frame. A move or lift stamped past the hold ends the wait at once.
class FingerTimedLongPress extends LongPressGestureRecognizer {
  FingerTimedLongPress({required super.duration, super.debugOwner});

  /// How long the page is free before a hold is taken. 24 ms was too short: a
  /// lift of 80 ms still came after it (Chrome, a role card's press drawn in
  /// 280 ms).
  static const quiet = Duration(milliseconds: 40);
  static const _look = Duration(milliseconds: 10);

  /// How many times it listens at most, each blocked one about a frame long:
  /// so a real hold there shows at most this many frames late.
  static const liftFrames = 4;

  Duration? _landed;
  var _accepted = false;

  /// The deadline's own timer has run.
  var _timeUp = false;

  /// The frame callback that takes the hold.
  int? _nextFrame;

  /// Listening for a lift the browser kept back.
  Timer? _listening;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (state == GestureRecognizerState.ready) {
      _landed = event.timeStamp;
      _accepted = false;
      _listening = Timer(deadline! - quiet, () => _listen(liftFrames));
    }
    super.addAllowedPointer(event);
  }

  /// The timer alone never takes a hold ([_listen] does).
  @override
  void didExceedDeadline() {
    _timeUp = true;
    if (_inTheTimer && !_accepted) _hold();
  }

  /// Waits until the page has been free for [quiet], looked at every [_look]: a
  /// block inside it starts the wait again, [times] waits in all.
  void _listen(int times) {
    final since = GestureBinding.instance.samplingClock.stopwatch()..start();
    void look(Duration due) {
      _listening = Timer(due - since.elapsed, () {
        _listening = null;
        final blocked = since.elapsed - due > _displayFrame();
        if (blocked && times > 1) return _listen(times - 1);
        if (!blocked && due < quiet) return look(due + _look);
        _nextFrame = SchedulerBinding.instance.scheduleFrameCallback((_) {
          _nextFrame = null;
          _holdIfStillDown();
        });
      });
    }

    look(_look);
  }

  /// A lift handled meanwhile made it a tap and stopped the tracking.
  void _holdIfStillDown() {
    if (state == GestureRecognizerState.possible) _hold();
  }

  void _hold() {
    _stopWaiting();
    _accepted = true;
    super.didExceedDeadline();
  }

  void _stopWaiting() {
    if (_nextFrame case final id?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    }
    _nextFrame = null;
    _listening?.cancel();
    _listening = null;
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

  /// Another recognizer has the finger: nothing is left to listen for.
  @override
  void rejectGesture(int pointer) {
    if (pointer == primaryPointer) _stopWaiting();
    super.rejectGesture(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _stopWaiting();
    _landed = null;
    _timeUp = false;
    _accepted = false;
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  void dispose() {
    _stopWaiting();
    super.dispose();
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
