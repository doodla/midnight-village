import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import 'primary_button.dart';
import 'screen_frame.dart';
import 'square_foot.dart';

/// What stands at the foot of every screen: its one big button (and what
/// belongs to it) over the middle [share] of the phone's width, so the corner
/// at its left is free for the settings' opener on every screen, and [aside],
/// a small quiet thing, in the corner at its right ("Leave"). It is laid
/// [edge] from the sides of the phone, and is out of sight and reach while the
/// foot is [FootTaken], its room and its state kept.
class FootRow extends StatelessWidget {
  const FootRow({super.key, required this.child, this.aside});

  final Widget child;
  final Widget? aside;

  /// The big button's share of the phone's width, in its middle.
  static const share = 0.6;

  /// From the phone's side to what stands in a corner.
  static const edge = Space.sm;

  /// What a corner's target keeps clear round what is drawn in it, so the
  /// opener and [aside]'s words are as far from the phone's side.
  static const clear = Space.xs;

  /// Where words beside the opener begin, from the phone's side.
  static const words = edge + Sizes.finger + Space.xs;

  /// Between the button and what stands at either side of it, at most: on a
  /// narrow phone it gives way before [aside] is less than a finger wide.
  static const apart = Space.lg;

  /// The button's width on this phone.
  static double widthOf(BuildContext context) =>
      share * math.min(MediaQuery.sizeOf(context).width, ScreenFrame.maxWidth);

  /// The corner beside the button, from the phone's [edge] to the button.
  static double _cornerOf(BuildContext context) =>
      widthOf(context) * (1 - share) / share / 2 - edge;

  /// How far a piece standing [over] a large button must be lifted to clear the
  /// opener in the corner, in a foot that ends [end] from the safe bottom: the
  /// opener ends at [SquareFoot.edge] on every screen, the end board's foot
  /// lower on a low phone.
  static double clearOfCorner({required double over, required double end}) =>
      math.max(
        0,
        SquareFoot.edge +
            Sizes.finger -
            (end + ButtonSize.large.primaryHeight + over),
      );

  @override
  Widget build(BuildContext context) => UntilFootTaken(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        const Expanded(child: SizedBox.shrink()),
        SizedBox(width: widthOf(context), child: child),
        Expanded(
          child: switch (aside) {
            null => const SizedBox.shrink(),
            final aside => Padding(
              padding: EdgeInsets.only(
                left: (_cornerOf(context) - Sizes.finger).clamp(0, apart),
              ),
              child: Align(
                alignment: Alignment.centerRight,
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: Sizes.finger),
                  child: aside,
                ),
              ),
            ),
          },
        ),
      ],
    ),
  );
}

/// Round the screens: whether something open over them ([taken]) has a foot of
/// its own where theirs is (this phone's settings, whose button is "Close").
class FootTaken extends InheritedWidget {
  const FootTaken({super.key, required this.taken, required super.child});

  final bool taken;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FootTaken>()?.taken ?? false;

  @override
  bool updateShouldNotify(FootTaken old) => taken != old.taken;
}

/// [child] while the foot is the screen's own; while it is [FootTaken] it is
/// not seen, touched or read out, and nothing of it is lost: its size, its
/// state and what it is in the middle of go on.
class UntilFootTaken extends StatelessWidget {
  const UntilFootTaken({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Visibility(
    visible: !FootTaken.of(context),
    maintainState: true,
    maintainAnimation: true,
    maintainSize: true,
    child: child,
  );
}
