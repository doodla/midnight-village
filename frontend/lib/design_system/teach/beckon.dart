import 'dart:async';

import 'package:flutter/widgets.dart';

import '../layout/space.dart';

/// The one thing left to press, left alone: while it is [on], [child] lifts
/// [distance] and settles after [idle], [times] in all, then rests. A new
/// [ask] starts it afresh. Whoever presses in time never sees it, so it needs
/// no memory of who has learned what. With reduced motion it is still.
class Beckon extends StatefulWidget {
  const Beckon({
    super.key,
    required this.on,
    required this.ask,
    required this.child,
  });

  final bool on;

  /// What [child] asks for now ("Vote for Ben").
  final Object? ask;
  final Widget child;

  static const idle = Duration(milliseconds: 2500);
  static const times = 2;
  static const each = Duration(milliseconds: 360);
  static const distance = Space.sm;

  @override
  State<Beckon> createState() => _BeckonState();
}

class _BeckonState extends State<Beckon> with SingleTickerProviderStateMixin {
  late final _lift = AnimationController(vsync: this, duration: Beckon.each);
  late final _height = TweenSequence([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.0,
        end: -Beckon.distance,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 1,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: -Beckon.distance,
        end: 0.0,
      ).chain(CurveTween(curve: Curves.easeIn)),
      weight: 1,
    ),
  ]).animate(_lift);
  Timer? _next;

  @override
  void initState() {
    super.initState();
    _wait();
  }

  @override
  void didUpdateWidget(Beckon old) {
    super.didUpdateWidget(old);
    if (old.on != widget.on || old.ask != widget.ask) _wait();
  }

  void _wait() {
    _next?.cancel();
    _next = null;
    if (!widget.on) {
      _lift.value = 0;
      return;
    }
    _next = Timer.periodic(Beckon.idle, (timer) {
      if (timer.tick == Beckon.times) timer.cancel();
      if (!MediaQuery.disableAnimationsOf(context)) _lift.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _next?.cancel();
    _lift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _height,
    // Pressed where it rests, wherever it is drawn.
    builder: (context, child) => Transform.translate(
      offset: Offset(0, _height.value),
      transformHitTests: false,
      child: child,
    ),
    child: RepaintBoundary(child: widget.child),
  );
}
