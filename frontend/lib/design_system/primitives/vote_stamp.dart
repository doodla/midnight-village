import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';

/// The stamp of a vote on its slip (09), in two halves. [seal]: the seal comes
/// down the moment the vote is tapped, and the paper dips under it ([dip]).
/// [red]: once the server has the vote the red runs from the seal over the
/// slip, never before the seal is down; a quick answer makes the two one
/// press. The red leaves with the seal too: a vote on its way to another name
/// leaves none behind (two marks read as two votes), and lost it comes back.
/// Reduce motion, and a slip that opens given, is each end at once.
class VoteStamp {
  VoteStamp({
    required TickerProvider vsync,
    required bool stamped,
    required bool given,
    required this.onChanged,
  }) : _given = given && stamped,
       seal = AnimationController(
         vsync: vsync,
         duration: Motion.press,
         value: stamped ? 1 : 0,
       ),
       dip = AnimationController(vsync: vsync, duration: Motion.quick),
       red = AnimationController(
         vsync: vsync,
         duration: Motion.quick,
         value: given && stamped ? 1 : 0,
       ) {
    seal.addStatusListener(_sealed);
    red.addStatusListener((_) => onChanged());
  }

  /// A half has begun or come to its end: what the slip is made of changes.
  final VoidCallback onChanged;
  final AnimationController seal;
  final AnimationController dip;
  final AnimationController red;
  bool _given;

  /// The seal is on the paper, or on its way there or off it.
  bool get hasSeal => !seal.isDismissed;

  /// Some of the slip is red, and all of it.
  bool get hasRed => !red.isDismissed;
  bool get allRed => red.isCompleted;

  void _sealed(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      dip.reverse(from: 1);
      if (_given) red.forward();
    }
    onChanged();
  }

  /// The vote is [stamped] on this slip, and [given]: the server has it.
  void follow({
    required bool stamped,
    required bool given,
    required bool still,
  }) {
    _given = given && stamped;
    if (still) {
      seal.value = stamped ? 1 : 0;
      red.value = _given ? 1 : 0;
      dip.value = 0;
      return;
    }
    stamped ? seal.forward() : seal.reverse();
    if (!_given) {
      red.reverse();
    } else if (seal.isCompleted) {
      red.forward();
    }
  }

  void dispose() {
    seal.dispose();
    dip.dispose();
    red.dispose();
  }
}

/// The part of a slip the red has reached: a rough-edged round that grows
/// from [from], the seal's middle, until the whole paper is in it.
class RedReach extends CustomClipper<Path> {
  RedReach({
    required this.run,
    required this.seal,
    required this.from,
    required this.round,
  }) : super(reclip: Listenable.merge([run, seal]));

  final Animation<double> run;
  final Animation<double> seal;
  final Offset Function(Size slip) from;

  /// The seal's own round: how far it has reached as it starts, so the one
  /// seal lies on the red from its first frame.
  final double round;

  /// How far the torn edge strays, as a share of the round.
  static const rough = 0.012;

  /// Nearly even, so the eye can follow it over the slip.
  static const _pace = Curves.easeOutSine;

  /// The shadow round the paper is in it too.
  static const _past = Space.xl;

  @override
  Path getClip(Size size) {
    final centre = from(size);
    final far = [
      for (final corner in [
        Offset.zero,
        size.topRight(Offset.zero),
        size.bottomLeft(Offset.zero),
        size.bottomRight(Offset.zero),
      ])
        (corner - centre).distance,
    ].reduce(math.max);
    final whole = (far + _past) / (1 - 2 * rough);
    final least = round * seal.value;
    final radius = least + (whole - least) * _pace.transform(run.value);
    final path = Path();
    const steps = 360;
    for (var i = 0; i < steps; i++) {
      final a = 2 * math.pi * i / steps;
      final r =
          radius * (1 + rough * (math.sin(a * 41) + math.sin(a * 97 + 1)));
      final p = centre + Offset(math.cos(a), math.sin(a)) * r;
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  @override
  bool shouldReclip(RedReach old) => run != old.run || round != old.round;
}
