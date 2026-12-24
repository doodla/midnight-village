import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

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

  /// How long a page blocked across the deadline listens for a lift. No quick
  /// tap opened a card with 16 ms, 40 ms or 80 ms (Chrome, 1x and 4x slowed).
  static const quiet = Duration(milliseconds: 40);

  /// How many times it listens at most, each blocked one about a frame long:
  /// so a real hold there shows at most this many frames late.
  static const liftFrames = 4;

  Duration? _landed;
  var _accepted = false;

  /// Since the landing was handled, on the gestures' clock (the test's in a
  /// test): when the timer runs, how late it ran.
  Stopwatch? _sinceLanding;

  /// The frame callback that takes a hold whose timer has run.
  int? _nextFrame;

  /// Listening for a lift the browser kept back.
  Timer? _listening;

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
    if (_accepted || _nextFrame != null || _listening != null) return;
    if (_inTheTimer) return _hold();
    final ran = _sinceLanding?.elapsed;
    if (ran != null && ran - deadline! > _displayFrame()) {
      _listen(liftFrames);
    } else {
      _nextFrame = SchedulerBinding.instance.scheduleFrameCallback((_) {
        _nextFrame = null;
        _holdIfStillDown();
      });
    }
  }

  void _listen(int times) {
    final since = GestureBinding.instance.samplingClock.stopwatch()..start();
    _listening = Timer(quiet, () {
      _listening = null;
      final free = since.elapsed - quiet <= _displayFrame();
      free || times <= 1 ? _holdIfStillDown() : _listen(times - 1);
    });
  }

  /// A lift handled since the timer made it a tap and stopped the tracking.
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
      final waiting = _nextFrame != null || _listening != null;
      // Past the hold by the finger's own times; or the timer has run and
      // the times cannot say (events with none), so it decides, as before.
      if (held >= deadline! || (waiting && held == Duration.zero)) {
        _hold();
      }
    }
    super.handleEvent(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _stopWaiting();
    _landed = null;
    _sinceLanding = null;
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

/// Whether the `HoldToReveal` round this cover is being held now: the
/// hold cue's ring fills while it is (`HoldCue`).
class HoldPress extends InheritedWidget {
  const HoldPress({super.key, required this.held, required super.child});

  final bool held;

  /// False outside a `HoldToReveal`.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HoldPress>()?.held ?? false;

  @override
  bool updateShouldNotify(HoldPress old) => old.held != held;
}
