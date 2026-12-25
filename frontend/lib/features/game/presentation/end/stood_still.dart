import 'dart:async';

import 'package:flutter/animation.dart';

/// [clocks] of a board that leaves in a change of screen: nothing new happens
/// on it, its reveal and its story stand as they are. Not [leaving] after
/// all, those that ran go on from there.
class StoodStill {
  StoodStill(this.clocks);

  final List<AnimationController> clocks;
  final _stood = <AnimationController>{};

  /// [clock] is done, by a touch: it does not go on.
  void done(AnimationController clock) {
    clock.stop();
    _stood.remove(clock);
  }

  set leaving(bool leaving) {
    if (leaving) {
      _stood.addAll(clocks.where((clock) => clock.isAnimating));
      for (final clock in _stood) {
        clock.stop();
      }
    } else {
      for (final clock in _stood) {
        unawaited(clock.forward());
      }
      _stood.clear();
    }
  }
}
