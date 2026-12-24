part of 'countdown.dart';

/// What changes once, when a clock reads 0: [builder] is built again at
/// that moment and at no tick before it. For one deadline it never turns
/// back, as the number never counts back up.
class ClockZero extends StatefulWidget {
  const ClockZero({super.key, required this.countdown, required this.builder});

  final Countdown? countdown;
  final Widget Function(BuildContext context, bool atZero) builder;

  @override
  State<ClockZero> createState() => _ClockZeroState();
}

class _ClockZeroState extends State<ClockZero> {
  final _fewest = _Fewest();
  Timer? _end;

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
    _end?.cancel();
    super.dispose();
  }

  void _readAgain() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final reading = _fewest.read(widget.countdown);
    _end?.cancel();
    if (reading?.next case final next?) {
      final left = next + Duration(seconds: reading!.seconds - 1);
      _end = Timer(
        Duration(microseconds: math.max(1, left.inMicroseconds)),
        _readAgain,
      );
    }
    return widget.builder(context, reading?.seconds == 0);
  }
}
