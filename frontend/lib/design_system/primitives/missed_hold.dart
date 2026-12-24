import 'package:flutter/gestures.dart';

import '../../core/perf/perf.dart';
import 'finger_hold.dart';

/// Tells the recorder when a finger rested on a holdable card and left with
/// the face never drawn ([PerfRecorder.holdMissed]), and nothing else: a hold
/// that worked leaves no trace.
///
/// It only listens. The card says when the face is up, or when the hold is
/// owed nothing, with [excuse]; a finger that slid away, one of two on the
/// card, and a touch the browser took back are left out here.
class MissedHold {
  /// How long the finger must have been down, by the events' own times: far
  /// past the hold itself, so a slow tap is never one.
  static const enough = Duration(milliseconds: 500);

  var _fingers = 0;

  /// The landing of the finger still owed a face.
  PointerDownEvent? _owed;

  void landed(PointerDownEvent event) {
    _fingers++;
    _owed = _fingers == 1 && event.kind == PointerDeviceKind.touch
        ? event
        : null;
  }

  void moved(PointerEvent event) {
    final from = _owed;
    if (from == null || event.pointer != from.pointer) return;
    if ((event.position - from.position).distance > kTouchSlop) excuse();
  }

  void excuse() => _owed = null;

  void left(PointerEvent event) {
    _fingers--;
    moved(event);
    final from = _owed;
    if (from == null || event.pointer != from.pointer) return;
    excuse();
    if (event is PointerUpEvent &&
        fingerTime(from.timeStamp, event.timeStamp) >= enough) {
      Perf.recorder.holdMissed();
    }
  }
}
