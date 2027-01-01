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
  Future<void> press(Offset at, Duration length) => stroke(
    (part) => at + Offset(math.sin(part * 40) * 0.6, math.cos(part * 31) * 0.6),
    length,
  );

  /// Down at the start of [path], up at its end ([path] of 0 to 1).
  Future<void> stroke(Offset Function(double part) path, Duration length) {
    final done = Completer<void>();
    final gestures = GestureBinding.instance;
    final pointer = _pointer++;
    final view = WidgetsBinding.instance.platformDispatcher.views.first.viewId;
    final began = now();
    Duration time() => Duration(microseconds: (now() * 1000).round());
    var last = path(0);
    gestures.handlePointerEvent(
      PointerDownEvent(
        viewId: view,
        timeStamp: time(),
        pointer: pointer,
        kind: PointerDeviceKind.touch,
        position: last,
      ),
    );
    eachPicture((_) {
      final part = (now() - began) / length.inMilliseconds;
      if (part >= 1) {
        gestures.handlePointerEvent(
          PointerUpEvent(
            viewId: view,
            timeStamp: time(),
            pointer: pointer,
            kind: PointerDeviceKind.touch,
            position: last,
          ),
        );
        done.complete();
        return false;
      }
      final at = path(part);
      final move = PointerMoveEvent(
        viewId: view,
        timeStamp: time(),
        pointer: pointer,
        kind: PointerDeviceKind.touch,
        position: at,
        delta: at - last,
      );
      last = at;
      gestures.handlePointerEvent(move);
      onMoved(move);
      return true;
    });
    return done.future;
  }
}

/// Where the topmost [T] on screen is that [where] holds for, or null.
Offset? middleOf<T extends Widget>([bool Function(T widget)? where]) {
  Offset? found;
  void look(Element element) {
    final widget = element.widget;
    if (widget is T && (where == null || where(widget))) {
      final box = element.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        found = box.localToGlobal(box.size.center(Offset.zero));
      }
    }
    element.debugVisitOnstageChildren(look);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(look);
  return found;
}
