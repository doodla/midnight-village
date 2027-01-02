part of 'countdown.dart';

/// What reads a countdown's seconds on screen: the number, the candle, what
/// waits for 0. Each is woken when its own number drops, and the first to read
/// a new second has the others of its countdown read it too, so that all of
/// them change in one frame: on the web every frame draws the whole screen
/// again, and timers set for one moment fire up to 9 ms apart (measured).
mixin _ClockReader<W extends StatefulWidget> on State<W> {
  static final _all = <_ClockReader>{};

  Timer? _next;

  Countdown? countdownOf(W widget);

  /// Reads the clock: true when it reads something new, which is then built;
  /// else only its next wake is set.
  bool _look();

  @override
  void initState() {
    super.initState();
    _all.add(this);
    countdownOf(widget)?.moved?.addListener(_look);
  }

  @override
  void didUpdateWidget(W old) {
    super.didUpdateWidget(old);
    final was = countdownOf(old)?.moved;
    final now = countdownOf(widget)?.moved;
    if (was == now) return;
    was?.removeListener(_look);
    now?.addListener(_look);
  }

  @override
  void dispose() {
    _all.remove(this);
    countdownOf(widget)?.moved?.removeListener(_look);
    _next?.cancel();
    super.dispose();
  }

  /// Wakes it in [wait], in whole milliseconds rounded up: a browser cuts
  /// what is left over, and would wake it before the number drops.
  void _arm(Duration? wait) {
    _next?.cancel();
    if (wait == null) return;
    final ms = (wait.inMicroseconds / 1000).ceil();
    _next = Timer(Duration(milliseconds: math.max(1, ms)), _wake);
  }

  void _wake() {
    if (!_look()) return;
    final countdown = countdownOf(widget);
    for (final other in _all.toList()) {
      if (other != this && other._isOf(countdown)) other._look();
    }
  }

  bool _isOf(Countdown? countdown) =>
      mounted && countdownOf(widget) == countdown;
}
