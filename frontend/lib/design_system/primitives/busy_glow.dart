import 'package:flutter/widgets.dart';

import '../feel/ambient.dart';
import '../layout/space.dart';
import '../skin/skin.dart';

/// A control whose tap is on its way is lit from inside: a warm light from
/// its middle, under its words, breathing for as long as the tap is on its
/// way ([Ambient.continuous]), while the control stays pressed in
/// (`PrimaryButton`, `SecondaryButton`, `PaperScrap`, `TextAction`). Seen at
/// arm's length; nothing is added beside the words, so nothing moves. Laid
/// over the whole control ([Positioned.fill]) and below its words. With
/// reduce motion the light burns steadily.
///
/// Its cost on a frame: one gradient filled in its own layer.
class BusyGlow extends StatelessWidget {
  const BusyGlow({super.key, this.colour});

  /// The light's colour; the lantern amber of the ground when null.
  final Color? colour;

  /// Pressed in while busy: how far the control sinks.
  static const pressed = 0.96;

  @override
  Widget build(BuildContext context) {
    final colour = this.colour ?? context.ground.accent;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Ambient.continuous(
          still: 1,
          period: Motion.breath,
          builder: (context, breath, _) => CustomPaint(
            painter: _Glow(breath: breath, colour: colour),
          ),
        ),
      ),
    );
  }
}

class _Glow extends CustomPainter {
  _Glow({required this.breath, required this.colour}) : super(repaint: breath);

  final Animation<double> breath;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final strength = 0.55 + 0.45 * breath.value;
    final h = size.height;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(size.width / 2, h / 2)
      ..scale(size.width / h, 1);
    final light = Rect.fromCircle(center: Offset.zero, radius: h / 2);
    canvas
      ..drawRect(
        light,
        Paint()
          ..shader = RadialGradient(
            colors: [
              colour.withValues(alpha: 0.9 * strength),
              colour.withValues(alpha: 0.45 * strength),
              colour.withValues(alpha: 0),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(light),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Glow old) => old.breath != breath || old.colour != colour;
}
