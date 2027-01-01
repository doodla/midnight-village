import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/skin/paper_parts.dart';

// A fractional height exercises the last partial row. The width crosses
// multiple repeats, with a partial repeat at the right edge.
const _box = Size(83.2, 171.2);

Shader _draw(double? ratio, [Size box = _box]) {
  final canvas = TestRecordingCanvas();
  paintSkyGradient(
    canvas,
    box,
    PaperParts.standard.nightSky,
    -3.4,
    124.8,
    ratio,
  );
  final call = canvas.invocations.single.invocation;
  expect(call.memberName, #drawRect);
  expect(call.positionalArguments.first, Offset.zero & box);
  return (call.positionalArguments.last as Paint).shader!;
}

Future<Uint8List> _pixels(
  double ratio,
  List<Color> colors,
  double top,
  double bottom, {
  required bool strip,
}) async {
  final recorder = ui.PictureRecorder();
  paintSkyGradient(
    Canvas(recorder)..scale(ratio),
    _box,
    colors,
    top,
    bottom,
    strip ? ratio : null,
  );
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(
      (_box.width * ratio).ceil(),
      (_box.height * ratio).ceil(),
    );
    try {
      return (await image.toByteData())!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

void main() {
  test('one full-density strip, no handles kept after the draw', () {
    final images = <ui.Image>[];
    final pictures = <ui.Picture>[];
    final onImage = ui.Image.onCreate;
    final onPicture = ui.Picture.onCreate;
    ui.Image.onCreate = (image) {
      onImage?.call(image);
      images.add(image);
    };
    ui.Picture.onCreate = (picture) {
      onPicture?.call(picture);
      pictures.add(picture);
    };
    addTearDown(() {
      ui.Image.onCreate = onImage;
      ui.Picture.onCreate = onPicture;
    });

    const ratio = 2.625;
    final shader = _draw(ratio);
    expect(shader, isA<ImageShader>());
    expect(shader.debugDisposed, isTrue);
    expect(images.single.width, 8);
    expect(images.single.height, (_box.height * ratio).ceil());
    expect(images.single.debugDisposed, isTrue);
    expect(pictures.single.debugDisposed, isTrue);
  });

  test('direct gradients remain available at any zoom', () {
    for (final ratio in [null, 0.5, double.infinity, double.nan]) {
      final shader = _draw(ratio);
      expect(shader, isA<ui.Gradient>());
      expect(shader.debugDisposed, isTrue);
    }
    expect(_draw(2, const Size(78, 2048)), isA<ImageShader>());
    expect(_draw(2, const Size(78, 2048.1)), isA<ui.Gradient>());
  });

  for (final ratio in [1.0, 1.5, 2.625, 3.0]) {
    test('each sky pixel matches the direct gradient at ${ratio}x', () async {
      const skin = PaperParts.standard;
      for (final (colors, top, bottom) in [
        (skin.nightSky, -3.4, 124.8),
        (skin.dawnSky, 12.23, 193.24),
      ]) {
        final expected = await _pixels(
          ratio,
          colors,
          top,
          bottom,
          strip: false,
        );
        final actual = await _pixels(ratio, colors, top, bottom, strip: true);
        expect(actual.length, expected.length);
        for (var i = 0; i < expected.length; i++) {
          if ((actual[i] - expected[i]).abs() > 1) {
            fail('Channel $i at $top: ${actual[i]}, expected ${expected[i]}');
          }
        }
      }
    });
  }
}
