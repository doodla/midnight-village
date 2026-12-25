import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../board/board_sign.dart';
import '../../board/card_front_paint.dart';

/// Everything the card in the hand is drawn from, in ONE picture made before
/// the finger comes: the back, the face, the face as it lies on a folded edge
/// (top and bottom) and a soft corner for the shadow. No blur, clip or text is
/// worked out while the card moves. [dispose] it when the card is put away.
class PaperPicture {
  PaperPicture._(this.image, this.wide, this.high)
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

  /// The widest a card is drawn, in pixels.
  static const _most = 720.0;
  static const double soft = 32;

  /// How much of the soft corner is the fade.
  static const double fade = 16;

  final ui.Image image;
  final ImageShader shader;

  /// The card in the picture.
  final double wide;
  final double high;

  Offset get back => Offset.zero;
  Offset get face => Offset(wide, 0);
  Offset get fold => Offset(wide * 2, 0);
  Offset get shadow => Offset(wide * 3, 0);

  void dispose() {
    shader.dispose();
    image.dispose();
  }

  /// [back] is the paper piece of a covered card, [front] what a finger opens:
  /// whole as the board draws it, and on a folded edge the name with a strip of
  /// the portrait. [card] is how large it is held up, [ratio] the phone's.
  static Future<PaperPicture> make({
    required ui.Image? back,
    required CardFrontPaint front,
    required Size card,
    required double ratio,
  }) async {
    final sharp = math.min(ratio, _most / card.width);
    final wide = (card.width * sharp).ceilToDouble();
    final high = (card.height * sharp).ceilToDouble();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    void side(int place, void Function() draw) {
      canvas
        ..save()
        ..translate(wide * place, 0)
        ..clipRect(Rect.fromLTWH(0, 0, wide, high))
        ..scale(sharp);
      draw();
      canvas.restore();
    }

    final whole = Offset.zero & card;
    side(0, () {
      if (back != null) CardFrontPaint.drawPiece(canvas, back, whole);
    });
    side(1, () => front.paint(canvas, card));
    side(2, () {
      if (front.paper case final paper?) {
        CardFrontPaint.drawPiece(canvas, paper, whole);
      }
      // each edge upside down, so that it reads once it is folded over
      final u = card.width / 230;
      for (final low in [false, true]) {
        canvas
          ..save()
          ..clipRect(
            Rect.fromLTWH(
              0,
              low ? card.height / 2 : 0,
              card.width,
              card.height / 2,
            ),
          )
          ..translate(card.width / 2, low ? card.height : 0)
          ..scale(1, -1);
        _write(canvas, front, Offset(0, low ? 28 * u : -28 * u), 190 * u);
        front.drawPortrait(
          canvas,
          Rect.fromLTWH(-98 * u, low ? 50 * u : -200 * u, 196 * u, 150 * u),
        );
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
    return PaperPicture._(image, wide, high);
  }

  /// The name alone, on one line, as large as [room] lets it be.
  static void _write(
    Canvas canvas,
    CardFrontPaint front,
    Offset at,
    double room,
  ) {
    final style = front.type.headline.copyWith(color: BoardPaper.ink);
    TextPainter set(double size) => TextPainter(
      text: TextSpan(
        text: front.name ?? front.told.first,
        style: style.copyWith(fontSize: size),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final size = front.scaler.scale(style.fontSize!);
    var text = set(size);
    if (text.width > room) {
      text.dispose();
      text = set(size * room / text.width);
    }
    text.paint(canvas, at - Offset(text.width / 2, text.height / 2));
    text.dispose();
  }
}
