import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import 'haptics.dart';

/// Moves [child] once each time [knocks] grows, by [draw] from 0 to 1; at rest
/// it is [child] alone. Paint only: what a finger touches never moves.
/// Reduce motion: it stands as [still] for as long, and is back.
class _OnceAKnock extends StatefulWidget {
  const _OnceAKnock({
    required this.knocks,
    required this.over,
    required this.draw,
    required this.still,
    required this.child,
    this.unlessTouched = false,
  });

  final int knocks;
  final Duration over;
  final Matrix4 Function(double t) draw;
  final Matrix4 still;
  final Widget child;

  /// Under a finger it stays, or goes back, where it lies.
  final bool unlessTouched;

  @override
  State<_OnceAKnock> createState() => _OnceAKnockState();
}

class _OnceAKnockState extends State<_OnceAKnock>
    with SingleTickerProviderStateMixin {
  late final _move = AnimationController(
    vsync: this,
    value: 1,
    duration: widget.over,
    animationBehavior: AnimationBehavior.preserve,
  );
  var _reduced = false;
  final _fingers = <int>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(_OnceAKnock old) {
    super.didUpdateWidget(old);
    if (widget.knocks <= old.knocks || _fingers.isNotEmpty) return;
    _move.forward(from: 0);
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final moved = AnimatedBuilder(
      animation: _move,
      child: widget.child,
      builder: (context, child) => Transform(
        transform: _move.isCompleted
            ? Matrix4.identity()
            : _reduced
            ? widget.still
            : widget.draw(_move.value),
        alignment: Alignment.center,
        transformHitTests: false,
        child: child,
      ),
    );
    if (!widget.unlessTouched) return moved;
    return Listener(
      onPointerDown: (event) {
        _fingers.add(event.pointer);
        _move.value = 1;
      },
      onPointerUp: (event) => _fingers.remove(event.pointer),
      onPointerCancel: (event) => _fingers.remove(event.pointer),
      child: moved,
    );
  }
}

/// The hourglass of the player who is knocked for turns over, once a knock.
class KnockTurn extends StatelessWidget {
  const KnockTurn({super.key, required this.knocks, required this.child});

  final int knocks;
  final Widget child;

  @override
  Widget build(BuildContext context) => _OnceAKnock(
    knocks: knocks,
    over: Motion.scene,
    draw: (t) => Matrix4.rotationZ(math.pi * Curves.easeInOutBack.transform(t)),
    still: Matrix4.rotationZ(math.pi / 2),
    child: child,
  );
}

/// The phone of the player who is knocked for: one buzz, and its button nods
/// twice, the second time less; never under their finger. A knock is the
/// day's, whatever the sky over it ([OpenDay]).
class KnockNod extends StatelessWidget {
  const KnockNod({
    super.key,
    required this.knocks,
    this.cardOpen = false,
    required this.child,
  });

  final int knocks;

  /// Their card is open in their hand: the button nods alone.
  final bool cardOpen;
  final Widget child;

  static const _deep = Space.sm;

  @override
  Widget build(BuildContext context) => OpenDay(
    child: _Buzz(
      knocks: knocks,
      silent: cardOpen,
      child: _OnceAKnock(
        knocks: knocks,
        over: Motion.scene,
        unlessTouched: true,
        draw: (t) => Matrix4.translationValues(
          0,
          -_deep * (1 - t) * math.sin(2 * math.pi * t).abs(),
          0,
        ),
        still: Matrix4.translationValues(0, -_deep, 0),
        child: child,
      ),
    ),
  );
}

class _Buzz extends StatefulWidget {
  const _Buzz({
    required this.knocks,
    required this.silent,
    required this.child,
  });

  final int knocks;
  final bool silent;
  final Widget child;

  @override
  State<_Buzz> createState() => _BuzzState();
}

class _BuzzState extends State<_Buzz> {
  @override
  void didUpdateWidget(_Buzz old) {
    super.didUpdateWidget(old);
    if (widget.knocks > old.knocks && !widget.silent) Haptics.thud(context);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
