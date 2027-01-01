import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'deckle_parts.dart';

/// The grain of paper.
///
/// A small tile of speckle and fibre, drawn once (seeded, so every phone
/// makes the same one), kept for the life of the app and tiled
/// over a paper fill as a [DecorationImage]. Nothing is drawn per frame and
/// no layer is saved: a tile is a few image draws.
abstract final class PaperGrain {
  /// The tile's side in logical pixels (made at [density] times that).
  static const tile = 96.0;
  static const density = 2.0;

  /// How much of it shows over a paper fill.
  static const opacity = 0.5;

  static const _seed = 1123;
  static const _specks = 380;
  static const _fibres = 26;

  static ImageProvider? _provider;
  static ui.Image? _tile;

  /// The tile itself, at [density] (a shader over a shape that is no box:
  /// the cut title's letters).
  static ui.Image get tileImage => _tile ??= _make();

  /// The grain as an image provider that has its image at once.
  static ImageProvider get provider => _provider ??= _GrainProvider(tileImage);

  /// The tiled grain over a paper fill, for a [BoxDecoration.image].
  static final image = DecorationImage(
    image: provider,
    repeat: ImageRepeat.repeat,
    scale: density,
    opacity: opacity,
  );

  /// The grain tiled over [rect] on [canvas], exactly as [image] paints it
  /// in a decoration (a torn piece paints its own, in parts: `DeckleBorder`).
  static void paintOver(Canvas canvas, Rect rect) {
    final grain = image;
    paintImage(
      canvas: canvas,
      rect: rect,
      image: tileImage,
      scale: grain.scale,
      opacity: grain.opacity,
      repeat: grain.repeat,
      alignment: grain.alignment.resolve(null),
      filterQuality: grain.filterQuality,
      isAntiAlias: grain.isAntiAlias,
    );
  }

  /// The grain [paintOver] gives over [rect], only within [parts]. A
  /// single tile shader serves all four bands, laid and repeated
  /// as [paintOver] lays its tiles. A torn band paints its grain so, one
  /// draw as cheap as its fill on every frame, however many tiles it crosses.
  /// Where two tiles meet, a smoothed grain at a ratio that is not the
  /// tile's own blends across the seam instead of stopping at it.
  static void paintParts(Canvas canvas, Rect rect, DeckleParts parts) {
    if (rect.isEmpty) return;
    final grain = image;
    final tile = tileImage;
    final input = Size(tile.width.toDouble(), tile.height.toDouble());
    final fitted = applyBoxFit(
      BoxFit.scaleDown,
      input / grain.scale,
      rect.size,
    );
    final source = Alignment.center.inscribe(
      fitted.source * grain.scale,
      Offset.zero & input,
    );
    final at = Alignment.center.inscribe(fitted.destination, rect);
    final repeat = at.size != rect.size;
    final (sx, sy) = (at.width / source.width, at.height / source.height);
    final place = Float64List.fromList([
      sx, 0, 0, 0, //
      0, sy, 0, 0, //
      0, 0, 1, 0, //
      at.left - source.left * sx, at.top - source.top * sy, 0, 1,
    ]);
    final mode = repeat ? TileMode.repeated : TileMode.clamp;
    final shader = ImageShader(
      tile,
      mode,
      mode,
      place,
      filterQuality: grain.filterQuality,
    );
    try {
      final paint = Paint()
        ..color = Color.fromRGBO(0, 0, 0, grain.opacity)
        ..filterQuality = grain.filterQuality
        ..shader = shader;
      // DeckleParts saves and restores the canvas around each part.
      parts.paint(canvas, (fill, _) {
        if (fill == null) {
          paintOver(canvas, rect);
        } else {
          canvas.clipRect(repeat ? rect : at, doAntiAlias: repeat);
          canvas.drawPath(fill, paint);
        }
      });
    } finally {
      shader.dispose();
    }
  }

  static ui.Image _make() {
    final random = math.Random(_seed);
    final side = tile * density;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final dark = Paint()..color = const Color(0x2E2A2030);
    final light = Paint()..color = const Color(0x40FFFFFF);
    for (var i = 0; i < _specks; i++) {
      final at = Offset(random.nextDouble() * side, random.nextDouble() * side);
      final r = (0.4 + random.nextDouble() * 0.9) * density;
      canvas.drawCircle(at, r, random.nextBool() ? dark : light);
    }
    final fibre = Paint()
      ..strokeWidth = 0.6 * density
      ..strokeCap = StrokeCap.round
      ..color = const Color(0x1F3A2F24);
    for (var i = 0; i < _fibres; i++) {
      final from = Offset(
        random.nextDouble() * side,
        random.nextDouble() * side,
      );
      final angle = random.nextDouble() * math.pi;
      final length = (4 + random.nextDouble() * 10) * density;
      canvas.drawLine(
        from,
        from + Offset(math.cos(angle), math.sin(angle)) * length,
        fibre,
      );
    }
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(side.round(), side.round());
    } finally {
      picture.dispose();
    }
  }
}

class _GrainProvider extends ImageProvider<_GrainProvider> {
  const _GrainProvider(this.image);

  final ui.Image image;

  @override
  Future<_GrainProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_GrainProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    _GrainProvider key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    SynchronousFuture<ImageInfo>(ImageInfo(image: image.clone(), scale: 1)),
  );

  @override
  bool operator ==(Object other) =>
      other is _GrainProvider && other.image == image;

  @override
  int get hashCode => identityHashCode(image);
}
