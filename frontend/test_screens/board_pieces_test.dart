// Draws the paper pieces of the painted board (cards with their backs, the
// blank front, the name and title signs) from the app's own paper, rim, torn
// edge, grain and shadow in the picture, so the app only loads them. Run after
// a card back changes; not part of `just flutter-test`:
//
//   flutter test test_screens/board_pieces_test.dart \
//     --dart-define=PIECES_DIR=/some/folder
//   uv run --with pillow python -c "import glob; from PIL import Image
//   for f in glob.glob('/some/folder/*.png'): Image.open(f).save(
//   'assets/skins/shadow_paper/board/' + f.split('/')[-1][:-3] + 'webp',
//   quality=84, method=6)"
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_pictures.dart';
import 'package:midnight_village/design_system/primitives/deckle.dart';
import 'package:midnight_village/design_system/skin/card_back.dart';

const _dir = String.fromEnvironment(
  'PIECES_DIR',
  defaultValue: 'build/board_pieces',
);

const _bone = Color(0xFFECE4D0);
const _sign = Color(0xFFE9E2D0);
const _own = Color(0xFFE3A13A);
const _line = Color(0xFF8C281F);

Future<void> _save(
  PieceShape shape,
  String name,
  void Function(Canvas) paint,
) async {
  final whole = shape.pixels;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(whole.width / shape.whole.width, whole.height / shape.whole.height)
    ..translate(shape.margin, shape.margin);
  paint(canvas);
  final image = await recorder.endRecording().toImage(
    whole.width.round(),
    whole.height.round(),
  );
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$_dir/$name.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png!.buffer.asUint8List());
}

void _cast(Canvas canvas, Path shape, double down, double blur, Color colour) =>
    canvas.drawPath(
      shape.shift(Offset(0, down)),
      Paint()
        ..color = colour
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          Shadow.convertRadiusToSigma(blur),
        ),
    );

void _card(Canvas canvas, Size size, ui.Image? back) {
  final whole = Offset.zero & size;
  RRect rounded(double inset) => RRect.fromRectAndRadius(
    whole.deflate(inset),
    Radius.circular(math.max(1, 5 - inset)),
  );
  final outline = Path()..addRRect(rounded(0));
  _cast(canvas, outline, 5, 8, const Color(0xBB000000));
  _cast(canvas, outline, 1, 2, const Color(0xFF000000));
  canvas
    ..drawRRect(rounded(0), Paint()..color = _bone)
    ..drawRRect(rounded(2.5), Paint()..color = back == null ? _bone : _line)
    ..clipRRect(rounded(4));
  final inside = whole.deflate(4);
  if (back == null) {
    canvas.drawRect(inside, Paint()..color = _sign);
    const DeckleBorder(seed: 5, grain: true).paint(canvas, inside);
    return;
  }
  final art = Size(back.width.toDouble(), back.height.toDouble());
  canvas.drawImageRect(
    back,
    Alignment.center.inscribe(
      applyBoxFit(BoxFit.cover, art, inside.size).source,
      Offset.zero & art,
    ),
    inside,
    Paint()..filterQuality = FilterQuality.high,
  );
}

void _strip(Canvas canvas, Size size, int seed, Color colour) {
  final box = Offset.zero & size;
  final edge = DeckleBorder(seed: seed, torn: true, grain: true);
  final shape = edge.getOuterPath(box);
  _cast(canvas, shape, 2, 3, const Color(0x99000000));
  canvas.drawPath(shape, Paint()..color = colour);
  edge.paint(canvas, box);
}

void main() {
  testWidgets('the board\'s pieces', (tester) async {
    await tester.runAsync(() async {
      {
        const shape = PieceShape.card;
        for (final back in [null, ...CardBack.values]) {
          ui.Image? art;
          if (back != null) {
            final codec = await ui.instantiateImageCodec(
              File(
                'assets/skins/shadow_paper/scenes/'
                'card_back_${back.fileName}.webp',
              ).readAsBytesSync(),
            );
            art = (await codec.getNextFrame()).image;
          }
          await _save(
            shape,
            shape.file(back?.fileName ?? 'front'),
            (canvas) => _card(canvas, shape.size, art),
          );
        }
      }
      for (final (i, shape) in PieceShape.signs.indexed) {
        await _save(
          shape,
          shape.file('sign'),
          (canvas) => _strip(canvas, shape.size, 31 + i, _sign),
        );
      }
      await _save(
        PieceShape.signs.first,
        PieceShape.signs.first.file('own'),
        (canvas) => _strip(canvas, PieceShape.signs.first.size, 40, _own),
      );
      const box = Rect.fromLTWH(0, 0, 240, 240);
      final light = ui.PictureRecorder();
      Canvas(light).drawRect(
        box,
        Paint()
          ..shader = const RadialGradient(
            colors: [Color(0x66FFB850), Color(0x22FFA03A), Color(0x00FFA03A)],
            stops: [0, 0.4, 0.68],
          ).createShader(box),
      );
      final glow = await light.endRecording().toImage(240, 240);
      File('$_dir/glow.png').writeAsBytesSync(
        (await glow.toByteData(
          format: ui.ImageByteFormat.png,
        ))!.buffer.asUint8List(),
      );
      for (final (i, shape) in PieceShape.titles.indexed) {
        await _save(
          shape,
          shape.file('title'),
          (canvas) => _strip(canvas, shape.size, 50 + i, _sign),
        );
      }
    });
  });
}
