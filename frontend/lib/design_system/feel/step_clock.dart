import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

/// A clock that moves by hand, like cut paper: a few still pictures a second,
/// and between two of them the phone draws nothing. For a small light or a
/// word on a page where many run at once: a ticker would ask for every frame.
class StepClock {
  StepClock([double value = 0]) : _at = ValueNotifier(value);

  /// How long each picture stands.
  static const step = Duration(milliseconds: 100);

  final ValueNotifier<double> _at;
  Timer? _next;

  /// Where it is, for a paint or a fade that listens.
  late final view = Animation.fromValueListenable(_at);

  bool get running => _next != null;
  double get value => _at.value;

  /// Puts it at [value], at once.
  set value(double value) {
    _stop();
    _at.value = value;
  }

  /// Moves it to [end] within [over], a [step] at a time, then [onEnd]; at
  /// once where there is no time to move in.
  void moveTo(
    double end, {
    required Duration over,
    Curve curve = Curves.linear,
    VoidCallback? onEnd,
  }) {
    _stop();
    final from = _at.value;
    final steps = math.max(
      1,
      (over.inMicroseconds / step.inMicroseconds).ceil(),
    );
    var done = 0;
    void tick() {
      done++;
      _at.value = lerpDouble(from, end, curve.transform(done / steps))!;
      if (done < steps) return;
      _stop();
      onEnd?.call();
    }

    if (over == Duration.zero) return tick();
    _next = Timer.periodic(step, (_) => tick());
  }

  void _stop() {
    _next?.cancel();
    _next = null;
  }

  void dispose() {
    _stop();
    _at.dispose();
  }
}
