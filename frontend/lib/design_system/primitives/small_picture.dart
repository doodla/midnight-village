import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import 'deckle.dart';

/// Draws each effect the deal and the card turn need once, small and off the
/// page: a browser builds an effect as it is first drawn, and the picture waits.
/// One at a time, only while nothing moves and [held] says no finger is down;
/// [halted] throws to end it. Gives the ms each took: the longest is the most a
/// tap could have waited. [letters] are those of the names on the table.
Future<List<double>> drawEffects({
  required TextStyle letters,
  required double Function() now,
  required bool Function() held,
  required void Function() halted,
}) async {
  await _read;
  final scheduler = SchedulerBinding.instance;
  final took = <double>[];
  for (final effect in _effects(letters)) {
    do {
      if (held()) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      } else if (scheduler.hasScheduledFrame) {
        await scheduler.endOfFrame;
      }
      // A touch waiting its turn is heard first.
      await Future<void>.delayed(Duration.zero);
      halted();
    } while (held() || scheduler.hasScheduledFrame);
    final began = now();
    await _draw(effect);
    took.add(now() - began);
  }
  return took;
}

const _size = 56;

Future<void> _draw(void Function(Canvas) effect) async {
  final image = _imageOf(effect, _size);
  try {
    // A picture is drawn only when something reads it, and reading it copies
    // every dot on the page's own thread: one dot, drawn from all of it, is read.
    final dot = _imageOf(
      (canvas) => canvas.drawImageRect(
        image,
        _all(image),
        const Rect.fromLTWH(0, 0, 1, 1),
        Paint(),
      ),
      1,
    );
    try {
      await dot.toByteData();
    } finally {
      dot.dispose();
    }
  } finally {
    image.dispose();
  }
}

ui.Image _imageOf(void Function(Canvas) paint, int size) {
  final recorder = ui.PictureRecorder();
  paint(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = picture.toImageSync(size, size);
  picture.dispose();
  return image;
}

/// A plain picture, read as the app's own are: one made here would be drawn
/// another way.
late final ui.Image _art;
final Future<void> _read = () async {
  // A PNG of 32 x 32, four of its bytes to a number.
  const png = [
    0x474e5089,
    0x0a1a0a0d,
    0x0d000000,
    0x52444849,
    0x20000000,
    0x20000000,
    0x00000208,
    0xed18fc00,
    0x000000a3,
    0x4144492b,
    0xedda7854,
    0x000141cd,
    0x30000440,
    0x2208b92e,
    0xf8257a88,
    0xd596056d,
    0x1c5e9713,
    0x02040813,
    0x10204081,
    0x3e5b0408,
    0xf001ea03,
    0xeada21c8,
    0x00000000,
    0x444e4549,
    0x826042ae,
  ];
  final codec = await ui.instantiateImageCodec(
    Uint32List.fromList(png).buffer.asUint8List(),
  );
  _art = (await codec.getNextFrame()).image;
}();

const _box = Rect.fromLTWH(8, 8, 40, 40);
const _sheet = Rect.fromLTWH(8, 8, 420, 620);
const _ink = Color(0xFF101820);

/// How a thing lies: [_deep] as a card in mid-turn, [_half] off the dots.
typedef _Place = void Function(Canvas canvas);
void _flat(Canvas canvas) {}
void _half(Canvas canvas) => canvas.translate(0.37, 0.41);
void _turned(Canvas canvas) => canvas
  ..translate(28, 28)
  ..rotate(0.2)
  ..translate(-28, -28);
void _deep(Canvas canvas) => canvas
  ..translate(28, 28)
  ..transform(
    (Matrix4.identity()
          ..setEntry(3, 2, 0.002)
          ..rotateX(0.5))
        .storage,
  )
  ..translate(-28, -28);

/// What cuts it: an edge, torn paper (small, or too large for the browser's
/// store of small shapes), a disc, corners.
void _edge(Canvas canvas) =>
    canvas.clipRect(_box.deflate(6), doAntiAlias: false);
void _torn(Canvas canvas) => canvas.clipPath(_wavy);
void _tornSheet(Canvas canvas) => canvas.clipPath(_paper(_sheet));
void _disc(Canvas canvas) => canvas.clipPath(Path()..addOval(_box));
_Place _corners(double x, double y) =>
    (canvas) => canvas.clipRRect(
      RRect.fromRectAndRadius(_box, Radius.elliptical(x, y)),
    );

Path _paper(Rect rect) => const DeckleBorder(seed: 41).getOuterPath(rect);
final Path _wavy = const DeckleBorder(
  seed: 41,
  round: true,
  blob: true,
).getOuterPath(_box);
final Path _notch = Path()
  ..addPolygon(const [
    Offset(10, 10),
    Offset(700, 10),
    Offset(700, 700),
    Offset(30, 30),
    Offset(10, 700),
  ], true);

Paint _line(double width) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..color = _ink;

Paint _picture({double opacity = 1, bool smooth = true}) => Paint()
  ..isAntiAlias = smooth
  ..filterQuality = FilterQuality.medium
  ..color = Color.fromRGBO(0, 0, 0, opacity);

void Function(Canvas) _image(Paint paint) => (canvas) {
  final image = _art;
  canvas.drawImageRect(image, _all(image), _box, paint);
};
Rect _all(ui.Image image) =>
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());

Paint _tiled({double opacity = 1, bool smooth = true}) =>
    _picture(opacity: opacity, smooth: smooth)
      ..shader = ui.ImageShader(
        _art,
        TileMode.repeated,
        TileMode.repeated,
        Matrix4.identity().storage,
        filterQuality: FilterQuality.medium,
      );

List<Color> _colours(int count) => [
  for (var i = 0; i < count; i++) Color.fromARGB(255, 40 * i, 90, 200 - 20 * i),
];
List<double> _stops(int count) => [
  for (var i = 0; i < count; i++) math.pow(i / (count - 1), 1.3).toDouble(),
];
void Function(Canvas) _sky(int count) =>
    (canvas) => canvas.drawRect(
      _box,
      Paint()
        ..shader = ui.Gradient.linear(
          _box.topCenter,
          _box.bottomCenter,
          _colours(count),
          _stops(count),
        ),
    );
void Function(Canvas) _glow(int count) =>
    (canvas) => canvas.drawRect(
      _box,
      Paint()
        ..shader = ui.Gradient.radial(_box.center, 22, [
          ..._colours(count - 1),
          const Color(0x00285AB4),
        ], _stops(count)),
    );

void Function(Canvas) _words(TextStyle style) => (canvas) {
  final words = TextPainter(
    text: TextSpan(
      text: NightCopy.you,
      style: style.copyWith(color: _ink),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  words
    ..paint(canvas, const Offset(10, 10))
    ..dispose();
};

void _faded(Canvas canvas) {
  canvas.saveLayer(_box, Paint());
  _image(_picture(smooth: false))(canvas);
  canvas
    ..drawRect(
      _box,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(
          _box.topCenter,
          _box.bottomCenter,
          [_ink, _ink.withValues(alpha: 0)],
          const [0.4, 1],
        ),
    )
    ..restore();
}

void _sheetOfPaper(Canvas canvas) {
  const border = DeckleBorder(
    seed: 41,
    grain: true,
    side: BorderSide(color: _ink),
  );
  canvas.drawPath(border.getOuterPath(_box), Paint()..color = _ink);
  border.paint(canvas, _box);
}

void Function(Canvas) _on(
  _Place place,
  void Function(Canvas) paint, [
  _Place cut = _flat,
  _Place cutAgain = _flat,
]) => (canvas) {
  place(canvas);
  cut(canvas);
  cutAgain(canvas);
  paint(canvas);
};

List<void Function(Canvas)> _effects(TextStyle letters) => [
  _on(_half, _glow(3)),
  _on(_flat, _sky(6)),
  _on(_half, _sky(6)),
  _on(_deep, _words(letters)),
  _on(_deep, _image(_picture()..filterQuality = FilterQuality.low)),
  _on(_deep, _image(_picture(smooth: false))),
  _on(_deep, _image(_picture(smooth: false)), _torn),
  _on(
    _deep,
    (canvas) => canvas.drawRect(
      _box,
      Paint()
        ..isAntiAlias = false
        ..color = _ink,
    ),
  ),
  _on(
    _deep,
    (canvas) => canvas.drawCircle(_box.center, 18, Paint()..color = _ink),
  ),
  _on(
    _deep,
    (canvas) => canvas.drawRRect(
      RRect.fromRectAndRadius(_box, const Radius.circular(8)),
      _line(0.5),
    ),
  ),
  for (final place in [_deep, _flat])
    _on(place, (canvas) => canvas.drawPath(_notch, _line(2))),
  for (final (place, cut) in [(_deep, _edge), (_flat, _flat), (_turned, _edge)])
    _on(
      place,
      (canvas) => canvas.drawPath(_paper(_sheet), _tiled(opacity: 0.5)),
      cut,
    ),
  _on(_deep, _glow(3), _edge),
  _on(_flat, (canvas) => canvas.drawRect(_box, _tiled()), _disc),
  _on(_deep, _image(_picture(smooth: false)), _edge),
  _on(_deep, _faded),
  _on(_deep, _image(_picture(smooth: false)), _edge, _torn),
  _on(_turned, _image(_picture(smooth: false)), _edge),
  _on(_flat, _image(_picture()), _torn),
  _on(_flat, _image(_picture()), _tornSheet),
  _on(_flat, (canvas) => canvas.drawPath(_notch, Paint()..color = _ink)),
  _on(_flat, (canvas) => canvas.drawRect(_box, _tiled()), _corners(6, 6)),
  _on(
    _half,
    (canvas) => canvas.drawRect(_box, _tiled(smooth: false)),
    _corners(9, 6),
  ),
  _on(_turned, _sheetOfPaper),
  _on(_deep, _sheetOfPaper),
  _on(_deep, _image(_picture()..filterQuality = FilterQuality.low), _edge),
  _on(_deep, _image(_picture())),
  _on(
    _turned,
    _image(
      _picture()..colorFilter = const ColorFilter.mode(_ink, BlendMode.srcIn),
    ),
    _edge,
  ),
  _on(_deep, (canvas) => canvas.drawPath(_wavy, _tiled(opacity: 0.5))),
];
