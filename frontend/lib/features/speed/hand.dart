import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'page_stub.dart' if (dart.library.js_interop) 'page_web.dart';

/// A finger on the real widgets: its touches go in where the phone's own do,
/// with a move for every picture the screen could show.
class Hand {
  Hand({required this.now, required this.onMoved});

  /// The clock a touch's own time is on (ms).
  final double Function() now;

  /// Told of each move once the app has had it.
  final void Function(PointerMoveEvent move) onMoved;

  // Far from any real finger's number.
  static const _first = 1 << 20;
  static var _pointer = _first;

  /// Whether [pointer] is a finger on the glass and not this one.
  static bool isReal(int pointer) => pointer < _first;

  static const _tap = Duration(milliseconds: 90);

  Future<void> tap(Offset at) => press(at, _tap);

  /// Stays at [at] as a thumb does, never quite still.
  Future<void> press(Offset at, Duration length) => _touch(
    (part) => at + Offset(math.sin(part * 40) * 0.6, math.cos(part * 31) * 0.6),
    length,
  );

  /// Down at the start of [path], up at its end ([path] of 0 to 1). A phone
  /// slow to draw is handed the moves it missed, each with its own time, as it
  /// is a real finger's: with none, a stroke over a card is a hold.
  Future<void> stroke(Offset Function(double part) path, Duration length) =>
      _touch(path, length, missedToo: true);

  static const _beat = 1000 / 60;

  Future<void> _touch(
    Offset Function(double part) path,
    Duration length, {
    bool missedToo = false,
  }) {
    final done = Completer<void>();
    final gestures = GestureBinding.instance;
    final pointer = _pointer++;
    final view = WidgetsBinding.instance.platformDispatcher.views.first.viewId;
    final began = now();
    final whole = length.inMilliseconds;
    Duration time(double at) => Duration(microseconds: (at * 1000).round());
    var last = path(0);
    var movedAt = began;
    gestures.handlePointerEvent(
      PointerDownEvent(
        viewId: view,
        timeStamp: time(began),
        pointer: pointer,
        kind: PointerDeviceKind.touch,
        position: last,
      ),
    );
    void moveAt(double moment) {
      final at = path((moment - began) / whole);
      final move = PointerMoveEvent(
        viewId: view,
        timeStamp: time(moment),
        pointer: pointer,
        kind: PointerDeviceKind.touch,
        position: at,
        delta: at - last,
      );
      last = at;
      movedAt = moment;
      gestures.handlePointerEvent(move);
      onMoved(move);
    }

    eachPicture((_) {
      final at = now();
      final over = at - began >= whole;
      final until = over ? began + whole : at;
      while (missedToo && until - movedAt > _beat * 1.5) {
        moveAt(movedAt + _beat);
      }
      if (!over) {
        moveAt(at);
        return true;
      }
      gestures.handlePointerEvent(
        PointerUpEvent(
          viewId: view,
          timeStamp: time(until),
          pointer: pointer,
          kind: PointerDeviceKind.touch,
          position: last,
        ),
      );
      done.complete();
      return false;
    });
    return done.future;
  }
}

/// Where the topmost [T] on screen is that [where] holds for, or null.
Offset? middleOf<T extends Widget>([bool Function(T widget)? where]) =>
    switch (boxOf<T>(where)) {
      final box? => box.localToGlobal(box.size.center(Offset.zero)),
      _ => null,
    };

/// The box of that [T].
RenderBox? boxOf<T extends Widget>([bool Function(T widget)? where]) {
  RenderBox? found;
  void look(Element element) {
    final widget = element.widget;
    if (widget is T && (where == null || where(widget))) {
      final box = element.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        found = box;
      }
    }
    element.debugVisitOnstageChildren(look);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(look);
  return found;
}
