import 'package:flutter/widgets.dart';

import '../layout/space.dart';

/// Motion for the seal on a ballot. The slip itself shows the server's
/// decision immediately, even if the seal is still landing.
class VoteStamp {
  VoteStamp({
    required TickerProvider vsync,
    required bool stamped,
    required this.onChanged,
  }) : seal = AnimationController(
         vsync: vsync,
         duration: Motion.press,
         value: stamped ? 1 : 0,
       ),
       dip = AnimationController(vsync: vsync, duration: Motion.quick) {
    seal.addStatusListener(_sealed);
  }

  final VoidCallback onChanged;
  final AnimationController seal;
  final AnimationController dip;

  bool get hasSeal => !seal.isDismissed;

  void _sealed(AnimationStatus status) {
    if (status == AnimationStatus.completed) dip.reverse(from: 1);
    onChanged();
  }

  void follow({required bool stamped, required bool still}) {
    if (still) {
      seal.value = stamped ? 1 : 0;
      dip.value = 0;
      return;
    }
    stamped ? seal.forward() : seal.reverse();
  }

  void dispose() {
    seal.dispose();
    dip.dispose();
  }
}
