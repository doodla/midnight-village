import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';

/// A card asking to be looked at: its lower edge lifts off the table, as a
/// player's thumb lifts a card to peek at it, stays a breath and lies down
/// again, now and then while [asks]. What is under it is never drawn. Every
/// phone's card does the same at the same moments, whatever the role.
/// Reduce motion: it lies still.
class LiftedEdge extends StatefulWidget {
  const LiftedEdge({super.key, required this.asks, required this.child});

  final bool asks;
  final Widget child;

  /// From one lift to the next, and the lift's own parts.
  static const every = Duration(milliseconds: 3600);
  static const first = Duration(milliseconds: 700);
  static const up = Duration(milliseconds: 320);
  static const stands = Duration(milliseconds: 420);
  static const down = Duration(milliseconds: 260);

  /// How far the edge swings up round the card's top.
  static const swing = 52 * math.pi / 180;

  @override
  State<LiftedEdge> createState() => _LiftedEdgeState();
}

class _LiftedEdgeState extends State<LiftedEdge>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: LiftedEdge.every,
  );

  double _at(Duration d) => d.inMicroseconds / LiftedEdge.every.inMicroseconds;

  double get _lift {
    final t = _clock.value;
    final a = _at(LiftedEdge.first);
    final b = a + _at(LiftedEdge.up);
    final c = b + _at(LiftedEdge.stands);
    final d = c + _at(LiftedEdge.down);
    if (t <= a || t >= d) return 0;
    if (t < b) return Curves.easeOutBack.transform((t - a) / (b - a));
    if (t < c) return 1;
    return 1 - Motion.fall.transform((t - c) / (d - c));
  }

  void _run() {
    final play = widget.asks && !MediaQuery.disableAnimationsOf(context);
    if (play && !_clock.isAnimating) {
      _clock.repeat();
    } else if (!play && _clock.isAnimating) {
      _clock
        ..stop()
        ..value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(LiftedEdge old) {
    super.didUpdateWidget(old);
    _run();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _clock,
    builder: (context, child) {
      final lift = _lift;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          // The dark under the lifted card, on its own place.
          if (lift > 0)
            Positioned.fill(
              bottom: Space.lg,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(
                    0xFF05060F,
                  ).withValues(alpha: 0.38 * lift.clamp(0, 1)),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          Transform(
            alignment: Alignment.topCenter,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0022)
              ..rotateX(-LiftedEdge.swing * lift),
            child: child,
          ),
        ],
      );
    },
    child: widget.child,
  );
}
