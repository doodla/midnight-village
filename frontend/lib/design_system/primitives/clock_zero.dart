part of 'countdown.dart';

/// What changes once, when a clock reads 0: [builder] is built again at
/// that moment and at no tick before it. For one deadline it never turns
/// back, as the number never counts back up. It reads the clock at each
/// second as [ClockTick] does, never waits out all that is left: a timer
/// stands still while the phone sleeps.
class ClockZero extends StatefulWidget {
  const ClockZero({super.key, required this.countdown, required this.builder});

  final Countdown? countdown;
  final Widget Function(BuildContext context, bool atZero) builder;

  @override
  State<ClockZero> createState() => _ClockZeroState();
}

class _ClockZeroState extends State<ClockZero> {
  final _fewest = _Fewest();
  Timer? _next;

  @override
  void initState() {
    super.initState();
    widget.countdown?.moved?.addListener(_readAgain);
  }

  @override
  void didUpdateWidget(ClockZero old) {
    super.didUpdateWidget(old);
    if (old.countdown?.moved != widget.countdown?.moved) {
      old.countdown?.moved?.removeListener(_readAgain);
      widget.countdown?.moved?.addListener(_readAgain);
    }
  }

  @override
  void dispose() {
    widget.countdown?.moved?.removeListener(_readAgain);
    _next?.cancel();
    super.dispose();
  }

  void _readAgain() {
    if (_read()) setState(() {});
  }

  /// Whether the clock reads 0; until it does, it is read again when the
  /// number drops.
  bool _read() {
    final reading = _fewest.read(widget.countdown);
    _next?.cancel();
    if (reading?.next case final next?) {
      _next = Timer(
        Duration(microseconds: math.max(1, next.inMicroseconds)),
        _readAgain,
      );
    }
    return reading?.seconds == 0;
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _read());
}
