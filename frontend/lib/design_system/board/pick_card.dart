import 'package:flutter/widgets.dart';

import '../feel/press.dart';
import '../layout/space.dart';
import '../primitives/paper_mark.dart';

/// A card hanging on the board that a finger may choose: it dips under the
/// finger, and [picked] it comes off the cloth with its shadow under it and the
/// tick every picked thing wears. All of it is moved or drawn once: no part of
/// the card is painted again on the way.
class PickCard extends StatelessWidget {
  const PickCard({
    super.key,
    required this.at,
    required this.press,
    required this.picked,
    required this.lift,
    this.tilt = 0,
    this.spread = false,
    required this.child,
  });

  /// Where it hangs in the box this fills.
  final Rect at;
  final Animation<double> press;
  final bool picked;

  /// How far up it comes: no further than its sign still holds its foot.
  final double lift;
  final double tilt;

  /// [child] draws the card in the whole box by itself: the own one, which
  /// leaves its place for the hand.
  final bool spread;
  final Widget child;

  static const _dip = Offset(0, 2);
  static const _mark = PaperMarkCorner.size;
  static const _over = PaperMarkCorner.hang;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    fit: StackFit.expand,
    children: [
      if (picked)
        Positioned.fromRect(
          rect: at.translate(3, 2).inflate(1),
          child: Transform.rotate(angle: tilt, child: const _Under()),
        ),
      AnimatedContainer(
        duration: Motion.within(context, Motion.quick),
        curve: Motion.curve,
        transform: Matrix4.translationValues(0, picked ? -lift : 0, 0),
        child: PressSink(
          press: press,
          by: _dip,
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              if (spread)
                child
              else
                Positioned.fromRect(
                  rect: at,
                  child: Transform.rotate(
                    angle: tilt,
                    child: RepaintBoundary(child: child),
                  ),
                ),
              if (picked)
                Positioned(
                  top: at.top - _over,
                  left: at.right + _over - _mark,
                  child: const PaperMark(size: _mark),
                ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// The shadow a lifted card leaves on the cloth: flat, as every one here.
class _Under extends StatelessWidget {
  const _Under();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      color: Color(0x8C04050F),
      borderRadius: BorderRadius.all(Radius.circular(5)),
    ),
  );
}
