import 'package:flutter/widgets.dart';

import '../feel/motion_transform.dart';
import '../layout/space.dart';

/// One still to come grows as it opens, from its finger ([from], off its
/// middle). Reduce motion: there.
class CardOpens extends StatefulWidget {
  const CardOpens({
    super.key,
    required this.from,
    required this.duration,
    required this.child,
  });

  final Offset from;
  final Duration duration;
  final Widget child;

  @override
  State<CardOpens> createState() => _CardOpensState();
}

class _CardOpensState extends State<CardOpens>
    with SingleTickerProviderStateMixin {
  late final _open = AnimationController(vsync: this, duration: widget.duration)
    ..forward();

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MotionTransform(
    animation: _open,
    alignment: Alignment.center,
    matrix: (t) {
      final scale = Motion.curve.transform(t);
      final off = widget.from * (1 - scale);
      return Matrix4.diagonal3Values(scale, scale, 1)
        ..setTranslationRaw(off.dx, off.dy, 0);
    },
    child: widget.child,
  );
}
