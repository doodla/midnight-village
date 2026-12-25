// Draws the paper pieces of the painted board (cards with their backs, the
// blank front, the papers of `tool/board_papers.py`) from the app's own paper,
// rim, torn edge, grain and shadow in the picture, so the app only loads them.
// That script says what is drawn, runs this and packs the files.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_pictures.dart';
import 'package:midnight_village/design_system/primitives/deckle.dart';
import 'package:midnight_village/design_system/skin/card_back.dart';

const _order = String.fromEnvironment('PIECES');
final _dir = File(_order).parent.path;

const _bone = Color(0xFFECE4D0);
const _sign = Color(0xFFE9E2D0);
const _line = Color(0xFF8C281F);

Future<void> _save(
  String file,
  Size size,
  void Function(Canvas) paint, {
  required double margin,
  required double sharp,
}) async {
  final whole = Size(size.width + 2 * margin, size.height + 2 * margin);
  final (wide, high) = (
    (whole.width * sharp).round(),
    (whole.height * sharp).round(),
  );
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(wide / whole.width, high / whole.height)
    ..translate(margin, margin);
  paint(canvas);
  await _write(file, await recorder.endRecording().toImage(wide, high));
}

Future<void> _write(String file, ui.Image image) async {
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$_dir/$file.png').writeAsBytesSync(png!.buffer.asUint8List());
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

/// The app's own shapes among [papers], each with the margin and the pixels it
/// is loaded with.
void _agree(List<Map<String, dynamic>> papers) {
  for (final (name, shapes) in [
    ('sign', PieceShape.signs),
    ('own', [PieceShape.sign66, PieceShape.sign150, PieceShape.strip330]),
    (
      'bone',
      [
        PieceShape.sheet200,
        PieceShape.strip330,
        PieceShape.chip106,
        PieceShape.strip166,
      ],
    ),
    ('dusk', [PieceShape.tab84low, PieceShape.chip106]),
    ('navy', [PieceShape.sheet125, PieceShape.sheet176, PieceShape.strip330]),
    ('red', [PieceShape.strip330low]),
    ('title', PieceShape.titles),
  ]) {
    for (final shape in shapes) {
      expect(
        papers,
        contains(
          allOf(
            containsPair('name', name),
            containsPair('width', shape.size.width),
            containsPair('height', shape.size.height),
            containsPair('margin', shape.margin),
            containsPair('sharp', shape.sharp),
          ),
        ),
        reason: 'PieceShape.${shape.name} has no such paper',
      );
    }
  }
}

void main() {
  testWidgets('the board\'s pieces', (tester) async {
    final order =
        jsonDecode(File(_order).readAsStringSync()) as Map<String, dynamic>;
    final only = (order['only'] as List).cast<String>();
    final papers = (order['papers'] as List).cast<Map<String, dynamic>>();
    _agree(papers);
    await tester.runAsync(() async {
      for (final back in [
        if (only.contains('cards')) ...[null, ...CardBack.values],
      ]) {
        const shape = PieceShape.card;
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
          shape.file(back?.fileName ?? 'front'),
          shape.size,
          (canvas) => _card(canvas, shape.size, art),
          margin: shape.margin,
          sharp: shape.sharp,
        );
      }
      for (final paper in papers) {
        final name = paper['name'] as String;
        if (!only.contains(name)) continue;
        double number(String key) => (paper[key] as num).toDouble();
        final size = Size(number('width'), number('height'));
        final colour = int.parse('FF${paper['paper']}', radix: 16);
        await _save(
          '${name}_${size.width.round()}x${size.height.round()}',
          size,
          (canvas) => _strip(canvas, size, paper['tear'] as int, Color(colour)),
          margin: number('margin'),
          sharp: number('sharp'),
        );
      }
      if (!only.contains('glow')) return;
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
      await _write('glow', await light.endRecording().toImage(240, 240));
    });
  });
}
