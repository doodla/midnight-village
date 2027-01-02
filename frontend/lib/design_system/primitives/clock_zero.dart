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

class _ClockZeroState extends State<ClockZero> with _ClockReader<ClockZero> {
  final _fewest = _Fewest();

  @override
  Countdown? countdownOf(ClockZero widget) => widget.countdown;

  @override
  bool _look() {
    final atZero = _read();
    if (atZero) setState(() {});
    return atZero;
  }

  /// Whether the clock reads 0; until it does, it is read again when the
  /// number drops.
  bool _read() {
    final reading = _fewest.read(widget.countdown);
    _arm(reading?.next);
    return reading?.seconds == 0;
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _read());
}
