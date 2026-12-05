import 'package:material_ui/material_ui.dart';

import '../skin/paper_parts.dart';
import '../skin/skin.dart';
import '../skin/dress.dart';

/// A small cut-paper lantern, the village's own light (the one in the door's
/// window in 01): a paper body with ribs, a dark
/// cap and foot, a hard paper shadow, and a warm glow inside that is [lit]
/// from 0 (out, the paper alone, a shade duller) to 1 (burning). The glow is
/// the lantern amber of the ground (`Ground.accent`): art, never a fill of
/// the screen's own. Hung on a cord of [cord] px from whatever is above it
/// (`HangingLantern`).
class PaperLantern extends StatelessWidget {
  const PaperLantern({
    super.key,
    required this.width,
    required this.lit,
    this.cord = 0,
  });

  /// The body's width; the lantern is [heightFor] it tall, cord included.
  final double width;

  /// How brightly it burns, 0 to 1.
  final double lit;

  /// The cord it hangs on, above the cap.
  final double cord;

  /// The body's height for a [width].
  static double bodyHeight(double width) => width * 1.45;

  /// The whole height for a [width] and a [cord].
  static double heightFor(double width, double cord) =>
      cord + bodyHeight(width) + capHeight(width) * 2;

  static double capHeight(double width) => width * 0.18;

  /// How much duller its paper is, out.
  static const outDull = 0.25;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ground = context.ground;
    final lit = this.lit.clamp(0.0, 1.0);
    return CustomPaint(
      size: Size(width, heightFor(width, cord)),
      painter: _LanternPainter(
        cord: cord,
        lit: lit,
        paper: Color.lerp(ground.paper, ground.shadow, outDull * (1 - lit))!,
        rib: ground.hairline,
        cap: ground.paperEdge,
        ink: ground.outline,
        shadow: ground.shadow,
        glow: ground.accent,
        stroke: skin.shape.stroke,
        cut: context.dress.isPaper,
        parts: skin.parts,
      ),
    );
  }
}

class _LanternPainter extends CustomPainter {
  _LanternPainter({
    required this.cord,
    required this.lit,
    required this.paper,
    required this.rib,
    required this.cap,
    required this.ink,
    required this.shadow,
    required this.glow,
    required this.stroke,
    required this.parts,
    this.cut = false,
  });

  /// Dressed up: every part is a filled shape of paper (the cord a thin strip,
  /// the ribs slivers), no stroke and no outline.
  final bool cut;
  final double cord;
  final double lit;
  final Color paper;
  final Color rib;
  final Color cap;
  final Color ink;
  final Color shadow;
  final Color glow;
  final double stroke;
  final PaperParts parts;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final capH = PaperLantern.capHeight(w);
    final bodyH = PaperLantern.bodyHeight(w);
    final cx = w / 2;
    final bodyTop = cord + capH;
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.04, bodyTop, w * 0.92, bodyH),
      Radius.circular(w * 0.34),
    );

    // The cord, up to what it hangs from.
    if (cut) {
      canvas.drawRect(
        Rect.fromLTRB(cx - stroke * 0.4, 0, cx + stroke * 0.4, bodyTop),
        Paint()..color = ink,
      );
    } else {
      canvas.drawLine(
        Offset(cx, 0),
        Offset(cx, bodyTop),
        Paint()
          ..color = ink
          ..strokeWidth = stroke * 0.8,
      );
    }

    // The glow in the air round it, then the hard paper shadow.
    if (lit > 0) {
      final halo = Rect.fromCircle(
        center: body.center,
        radius: w * parts.lanternHalo,
      );
      canvas.drawCircle(
        body.center,
        w * parts.lanternHalo,
        Paint()
          ..shader = RadialGradient(
            colors: [
              glow.withValues(alpha: parts.lanternHaloAlpha * lit),
              glow.withValues(alpha: 0),
            ],
          ).createShader(halo),
      );
    }
    canvas.drawRRect(
      body.shift(Offset(w * parts.lanternCast.dx, w * parts.lanternCast.dy)),
      Paint()..color = shadow,
    );

    // The paper body, lit from inside.
    canvas.drawRRect(body, Paint()..color = paper);
    canvas.save();
    canvas.clipRRect(body);
    canvas.drawRect(
      body.outerRect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            glow.withValues(alpha: 0.95 * lit),
            glow.withValues(alpha: 0.55 * lit),
            glow.withValues(alpha: 0.08 * lit),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(body.outerRect),
    );
    // The ribs of the paper.
    final ribs = Paint()
      ..color = rib
      ..strokeWidth = stroke * 0.6
      ..style = PaintingStyle.stroke;
    for (final k in [-0.24, 0.0, 0.24]) {
      final x = cx + w * k;
      final top = cx + (x - cx) * 0.35;
      final bow = cx + (x - cx) * 1.5;
      if (cut) {
        // A sliver of darker paper: two curves a rib's width apart, filled.
        final half = stroke * 0.3;
        canvas.drawPath(
          Path()
            ..moveTo(top - half, bodyTop)
            ..quadraticBezierTo(
              bow - half,
              bodyTop + bodyH / 2,
              top - half,
              bodyTop + bodyH,
            )
            ..lineTo(top + half, bodyTop + bodyH)
            ..quadraticBezierTo(
              bow + half,
              bodyTop + bodyH / 2,
              top + half,
              bodyTop,
            )
            ..close(),
          Paint()..color = rib,
        );
        continue;
      }
      canvas.drawPath(
        Path()
          ..moveTo(top, bodyTop)
          ..quadraticBezierTo(bow, bodyTop + bodyH / 2, top, bodyTop + bodyH),
        ribs,
      );
    }
    canvas.restore();
    if (!cut) {
      canvas.drawRRect(
        body,
        Paint()
          ..color = ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke * 0.8,
      );
    }

    // The cap and the foot.
    final capPaint = Paint()..color = cap;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.24, cord, w * 0.52, capH),
        Radius.circular(capH * 0.4),
      ),
      capPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.24, bodyTop + bodyH, w * 0.52, capH),
        Radius.circular(capH * 0.4),
      ),
      capPaint,
    );
  }

  @override
  bool shouldRepaint(_LanternPainter old) =>
      old.lit != lit ||
      old.cord != cord ||
      old.paper != paper ||
      old.glow != glow ||
      old.ink != ink ||
      old.cut != cut;
}
