import 'package:flutter/widgets.dart';

import '../feel/ambient.dart';
import '../layout/space.dart';
import '../skin/skin.dart';

/// A control whose tap is on its way is lit: a warm light breathing for as
/// long as the tap is on its way ([Ambient.continuous]), while the control
/// stays pressed in (`PrimaryButton`, `SecondaryButton`, `PaperScrap`,
/// `TextAction`). Seen at arm's length; nothing is added beside the words, so
/// nothing moves. With reduce motion the light burns steadily.
///
/// [BusyGlow] lights a filled control from inside: from its middle, under
/// its dark words, laid over the whole control ([Positioned.fill]) and below
/// its words. [BusyGlow.around] lights words in a light ink on the ground at
/// their edge: in a band [reach] wide round the words' box, a [gap] away from
/// it, never under them, so they keep their contrast at every moment of the
/// breath.
///
/// Its cost on a frame: one gradient filled in its own layer.
class BusyGlow extends StatelessWidget {
  const BusyGlow({super.key, this.colour}) : child = null;

  const BusyGlow.around({super.key, required Widget this.child})
    : colour = null;

  /// The light's colour; the lantern amber of the ground when null.
  final Color? colour;

  /// The words it lights round, when it is an edge light.
  final Widget? child;

  /// Pressed in while busy: how far the control sinks.
  static const pressed = 0.96;

  /// How wide an edge light's band is.
  static const reach = Space.sm;

  /// The dark between the words' box and an edge light.
  static const gap = Space.xs;

  @override
  Widget build(BuildContext context) {
    final colour = this.colour ?? context.ground.accent;
    final light = IgnorePointer(
      child: ExcludeSemantics(
        child: Ambient.continuous(
          still: 1,
          period: Motion.breath,
          builder: (context, breath, _) => CustomPaint(
            painter: _Glow(breath: breath, colour: colour, edge: child != null),
          ),
        ),
      ),
    );
    final words = child;
    if (words == null) return light;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Positioned(
          left: -reach - gap,
          right: -reach - gap,
          top: -reach - gap,
          bottom: -reach - gap,
          child: light,
        ),
        words,
      ],
    );
  }
}

class _Glow extends CustomPainter {
  _Glow({required this.breath, required this.colour, required this.edge})
    : super(repaint: breath);

  final Animation<double> breath;
  final Color colour;

  /// Only the band [BusyGlow.reach] wide round the middle is lit.
  final bool edge;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final strength = 0.55 + 0.45 * breath.value;
    final h = size.height;
    final across = size.width / h;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(size.width / 2, h / 2)
      ..scale(across, 1);
    final r = h / 2;
    final light = Rect.fromCircle(center: Offset.zero, radius: r);
    final rim = edge ? 1 - BusyGlow.reach / r : 0.45;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          colour.withValues(alpha: 0.9 * strength),
          colour.withValues(alpha: (edge ? 0.9 : 0.45) * strength),
          colour.withValues(alpha: 0),
        ],
        stops: [0, rim.clamp(0, 1), 1],
      ).createShader(light);
    if (!edge) {
      canvas
        ..drawRect(light, paint)
        ..restore();
      return;
    }
    final side = (size.width / 2 - BusyGlow.reach) / across;
    final top = BusyGlow.reach - r;
    canvas
      ..drawRect(Rect.fromLTRB(-r, -r, r, top), paint)
      ..drawRect(Rect.fromLTRB(-r, -top, r, r), paint)
      ..drawRect(Rect.fromLTRB(-r, top, -side, -top), paint)
      ..drawRect(Rect.fromLTRB(side, top, r, -top), paint)
      ..restore();
  }

  @override
  bool shouldRepaint(_Glow old) =>
      old.breath != breath || old.colour != colour || old.edge != edge;
}
