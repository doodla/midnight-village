import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// Everything the card in the hand is drawn from, in ONE picture made before
/// the finger comes: the back, the face, the face as it lies on a folded edge
/// (top and bottom) and a soft corner for the shadow. No blur, clip or text is
/// worked out while the card moves. [dispose] it when the card is put away.
class PaperPicture {
  PaperPicture._(this.image, this.high)
    : shader = ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        Float64List.fromList(const [
          1,
          0,
          0,
          0,
          0,
          1,
          0,
          0,
          0,
          0,
          1,
          0,
          0,
          0,
          0,
          1,
        ]),
        filterQuality: FilterQuality.medium,
      );

  static const double wide = 512;
  static const double soft = 32;

  /// How much of the soft corner is the fade.
  static const double fade = 16;

  final ui.Image image;
  final ImageShader shader;

  /// The card's height in the picture.
  final double high;

  Offset get back => Offset.zero;
  Offset get face => const Offset(wide, 0);
  Offset get fold => const Offset(wide * 2, 0);
  Offset get shadow => const Offset(wide * 3, 0);

  void dispose() {
    shader.dispose();
    image.dispose();
  }

  /// [face] and [words] are the side a finger opens: a role and its name, or
  /// whatever else its player may know of it (a back, and a line that says so).
  static Future<PaperPicture> make({
    required ui.Image back,
    required ui.Image face,
    required String words,
    required double ratio,
    required TextStyle style,
    required Color paper,
    required Color line,
  }) async {
    final high = (wide * ratio).roundToDouble();
    final size = Size(wide, high);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    void card(double left, int seed, void Function() inside) {
      canvas
        ..save()
        ..translate(left, 0)
        ..clipPath(_torn(size, seed))
        ..drawColor(paper, BlendMode.src);
      inside();
      canvas.restore();
    }

    card(0, 1, () {
      _cover(canvas, back, Rect.fromLTWH(18, 18, wide - 36, high - 36), .5);
      canvas.drawRect(
        Rect.fromLTWH(20, 20, wide - 40, high - 40),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = line,
      );
    });
    card(wide, 3, () {
      _cover(canvas, face, Rect.fromLTWH(22, 22, wide - 44, high - 150), .2);
      _write(
        canvas,
        words,
        style,
        const Offset(wide / 2, 0),
        high - 70,
        82,
        440,
      );
    });
    card(wide * 2, 3, () {
      // each edge upside down, so that it reads once it is folded over
      const u = wide / 230;
      for (final low in [false, true]) {
        canvas
          ..save()
          ..clipRect(Rect.fromLTWH(0, low ? high / 2 : 0, wide, high / 2))
          ..translate(wide / 2, low ? high : 0)
          ..scale(1, -1);
        final y = low ? 26 * u : -24 * u;
        _write(canvas, words, style, Offset(0, y), 0, 34 * u, 170 * u);
        final box = Rect.fromLTWH(
          -98 * u,
          low ? 46 * u : -196 * u,
          196 * u,
          150 * u,
        );
        _cover(canvas, face, box, .05);
        canvas.restore();
      }
    });
    canvas.translate(wide * 3, 0);
    // two ramps on each other: soft at the two outer sides, full inside
    final corner = const Offset(0, 0) & const Size(soft, soft);
    canvas.saveLayer(corner, Paint());
    for (final across in [true, false]) {
      canvas.drawRect(
        corner,
        Paint()
          ..blendMode = across ? BlendMode.src : BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            Offset.zero,
            across ? const Offset(fade, 0) : const Offset(0, fade),
            const [
              Color(0x00000000),
              Color(0x40000000),
              Color(0xC0000000),
              Color(0xFF000000),
            ],
            const [0, .3, .7, 1],
          ),
      );
    }
    canvas.restore();
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (wide * 3 + soft).toInt(),
      high.toInt(),
    );
    picture.dispose();
    return PaperPicture._(image, high);
  }

  static void _write(
    Canvas canvas,
    String words,
    TextStyle style,
    Offset at,
    double y,
    double size,
    double room,
  ) {
    TextPainter set(double size) => TextPainter(
      text: TextSpan(
        text: words,
        style: style.copyWith(fontSize: size),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    var text = set(size);
    if (text.width > room) text = set(size * room / text.width);
    text.paint(canvas, at + Offset(-text.width / 2, y - text.height / 2));
    text.dispose();
  }

  static void _cover(Canvas canvas, ui.Image image, Rect to, double high) {
    final k = math.max(to.width / image.width, to.height / image.height);
    final w = to.width / k, h = to.height / k;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH((image.width - w) / 2, (image.height - h) * high, w, h),
      to,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  /// The ragged rim: the same tear for the same [seed].
  static Path _torn(Size size, int seed) {
    final w = size.width, h = size.height;
    final chance = math.Random(seed);
    final corners = [Offset.zero, Offset(w, 0), Offset(w, h), Offset(0, h)];
    final rim = <Offset>[];
    for (var side = 0; side < 4; side++) {
      final from = corners[side], to = corners[(side + 1) % 4];
      final way = (to - from) / (to - from).distance;
      final inwards = Offset(-way.dy, way.dx);
      for (var t = 0; t < 26; t++) {
        rim.add(
          Offset.lerp(from, to, t / 26)! +
              inwards * (2 + chance.nextDouble() * 5),
        );
      }
    }
    return Path()..addPolygon(rim, true);
  }
}
