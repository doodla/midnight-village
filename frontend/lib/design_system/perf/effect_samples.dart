import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// One effect of a coming scene, small and never shown: how it lies, what cuts
/// it and what it is painted with. The graphics card builds one program for
/// each such mix the first time it is drawn, and the drawing thread stands
/// still for it.
///
/// Every phone draws the same ones whatever it holds: a sample takes no game,
/// no role and no player.
class EffectSample {
  const EffectSample(this.lie, this.cut, this.paint, {this.large = false});

  final Lie lie;
  final Cut cut;
  final Sampled paint;

  /// Drawn seven times as large: past about 324 pixels a shape is cut out
  /// another way, by another program.
  final bool large;

  /// The side of the picture it is drawn on, in the screen's pixels.
  int get side => large ? 392 : 56;

  @override
  bool operator ==(Object other) =>
      other is EffectSample &&
      other.lie == lie &&
      other.cut == cut &&
      other.paint == paint &&
      other.large == large;

  @override
  int get hashCode => Object.hash(lie, cut, paint, large);

  @override
  String toString() =>
      '${lie.name} ${cut.name} ${paint.name}${large ? ' large' : ''}';

  ui.Picture record(ui.Image art) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(side / 56);
    _lay(canvas);
    _cut(canvas);
    _draw(canvas, art);
    return recorder.endRecording();
  }

  static const _box = Rect.fromLTWH(8, 8, 40, 40);
  static const _middle = Offset(28, 28);
  static const _ink = Color(0xFF405060);
  static const _shade = Color(0x66000000);
  static const _corner = Radius.circular(6);

  void _lay(Canvas canvas) {
    if (lie == Lie.half) return canvas.translate(0.37, 0.41);
    if (lie == Lie.flat) return;
    canvas.translate(_middle.dx, _middle.dy);
    if (lie == Lie.turned) {
      canvas.rotate(0.2);
    } else {
      final deep = Matrix4.identity()
        ..setEntry(3, 2, 0.002)
        ..rotateX(0.5);
      canvas.transform(Float64List.fromList(deep.storage));
    }
    canvas.translate(-_middle.dx, -_middle.dy);
  }

  void _cut(Canvas canvas) {
    if (cut == Cut.hard || cut == Cut.hardTorn) {
      canvas.clipRect(_box.deflate(6), doAntiAlias: false);
    }
    if (cut == Cut.torn || cut == Cut.hardTorn) canvas.clipPath(_torn());
  }

  void _draw(Canvas canvas, ui.Image art) {
    final ink = Paint()..color = _ink;
    switch (paint) {
      case Sampled.colour:
        canvas.drawRect(_box, ink);
      case Sampled.plainColour:
        canvas.drawRect(_box, ink..isAntiAlias = false);
      case Sampled.disc:
        canvas.drawCircle(_middle, 18, ink);
      case Sampled.torn:
        canvas.drawPath(_torn(), ink);
      case Sampled.flap:
        canvas.drawPath(_flap(), ink);
      case Sampled.words:
        _words(canvas);
      case Sampled.faintPicture:
        _picture(canvas, art, Paint()..color = const Color(0x80000000));
      case Sampled.grain:
        canvas.drawRect(_box, _grain(art, 1)..isAntiAlias = false);
      case Sampled.faintGrainTorn:
        canvas.drawPath(_torn(), _grain(art, 0.5));
      case Sampled.roundLayer:
        canvas.clipRRect(RRect.fromRectAndRadius(_box.deflate(2), _corner));
        _layer(canvas, art);
      case Sampled.fadedOut:
        _layer(canvas, art, _fadeOut());
      case Sampled.dusk:
        canvas.drawRect(_box, Paint()..shader = _down(6));
      case Sampled.softBox:
        canvas.drawRect(_box.deflate(4), _soft(3));
      case Sampled.softTorn:
        canvas.drawPath(_torn(), _soft(3));
    }
  }

  void _picture(Canvas canvas, ui.Image art, Paint paint) =>
      canvas.drawImageRect(
        art,
        Offset.zero & Size(art.width.toDouble(), art.height.toDouble()),
        _box,
        paint
          ..isAntiAlias = false
          ..filterQuality = FilterQuality.medium,
      );

  void _layer(Canvas canvas, ui.Image art, [Paint? over]) {
    canvas.saveLayer(over == null ? null : _box, Paint());
    _picture(canvas, art, Paint());
    if (over != null) canvas.drawRect(_box, over);
    canvas.restore();
  }

  void _words(Canvas canvas) {
    final words = TextPainter(
      text: const TextSpan(
        text: 'Ab',
        style: TextStyle(fontSize: 14, color: _ink),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    words
      ..paint(canvas, const Offset(10, 10))
      ..dispose();
  }

  Paint _soft(double sigma) => Paint()
    ..color = _shade
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);

  Paint _fadeOut() => Paint()
    ..shader = _down(3, clear: true)
    ..blendMode = BlendMode.dstOut;

  Paint _grain(ui.Image art, double strength) => Paint()
    ..color = Color.fromRGBO(0, 0, 0, strength)
    ..shader = ImageShader(
      art,
      TileMode.repeated,
      TileMode.repeated,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.medium,
    );

  static ui.Gradient _down(int stops, {bool clear = false}) =>
      ui.Gradient.linear(_box.topLeft, _box.bottomLeft, [
        for (var i = 0; i < stops; i++)
          Color.fromARGB(clear && i == stops - 1 ? 0 : 255, 40 * i, 90, 160),
      ], _stops(stops));

  /// Never evenly spaced: evenly spaced stops are another program.
  static List<double> _stops(int stops) => [
    for (var i = 0; i < stops; i++)
      if (i == 0) 0 else if (i == stops - 1) 1 else (i + 0.3) / stops,
  ];

  static Path _flap() => Path()
    ..addPolygon(const [Offset(10, 10), Offset(46, 10), Offset(28, 40)], true);

  static Path _torn() {
    final path = Path()..moveTo(_middle.dx + 19, _middle.dy);
    for (var i = 1; i <= 24; i++) {
      final out = Offset.fromDirection(
        (i - 0.5) * math.pi / 12,
        i.isEven ? 21 : 16,
      );
      final to = _middle + Offset.fromDirection(i * math.pi / 12, 19);
      path.quadraticBezierTo(
        _middle.dx + out.dx,
        _middle.dy + out.dy,
        to.dx,
        to.dy,
      );
    }
    return path..close();
  }
}

/// How a sample lies: upright, half a pixel off, turned, or leaning back.
enum Lie { flat, half, turned, deep }

/// What cuts a sample: nothing, a straight edge, a torn one, or both.
enum Cut { open, hard, torn, hardTorn }

enum Sampled {
  colour,
  plainColour,
  disc,
  torn,
  flap,
  words,
  faintPicture,
  grain,
  faintGrainTorn,
  roundLayer,
  fadedOut,
  dusk,
  softBox,
  softTorn,
}

/// What the table draws ahead, for the deal: the leaning cards first.
const List<EffectSample> effectSamples = [
  EffectSample(Lie.deep, Cut.hard, Sampled.colour),
  EffectSample(Lie.deep, Cut.hard, Sampled.grain),
  EffectSample(Lie.deep, Cut.hardTorn, Sampled.grain),
  EffectSample(Lie.deep, Cut.torn, Sampled.grain),
  EffectSample(Lie.deep, Cut.hard, Sampled.softBox),
  EffectSample(Lie.deep, Cut.open, Sampled.softBox),
  EffectSample(Lie.deep, Cut.hard, Sampled.torn),
  EffectSample(Lie.deep, Cut.open, Sampled.torn),
  EffectSample(Lie.deep, Cut.hard, Sampled.faintPicture),
  EffectSample(Lie.deep, Cut.open, Sampled.faintPicture),
  EffectSample(Lie.deep, Cut.hard, Sampled.faintGrainTorn),
  EffectSample(Lie.deep, Cut.open, Sampled.words),
  EffectSample(Lie.deep, Cut.open, Sampled.disc),
  EffectSample(Lie.deep, Cut.open, Sampled.plainColour),
  EffectSample(Lie.deep, Cut.torn, Sampled.fadedOut),
  EffectSample(Lie.turned, Cut.hard, Sampled.flap),
  EffectSample(Lie.flat, Cut.open, Sampled.dusk),
  EffectSample(Lie.half, Cut.open, Sampled.dusk),
  EffectSample(Lie.flat, Cut.open, Sampled.softTorn),
  EffectSample(Lie.flat, Cut.torn, Sampled.grain, large: true),
  EffectSample(Lie.flat, Cut.open, Sampled.roundLayer),
];
