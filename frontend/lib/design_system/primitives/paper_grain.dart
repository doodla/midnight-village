import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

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
  static DecorationImage get image => DecorationImage(
    image: provider,
    repeat: ImageRepeat.repeat,
    scale: density,
    opacity: opacity,
  );

  /// How the grain lies over [rect]: the part of the tile shown, and where
  /// its first copy goes, laid as [image] is in a decoration.
  static (Rect, Rect) _lay(Rect rect) {
    final grain = image;
    final input = Size(tileImage.width.toDouble(), tileImage.height.toDouble());
    final fitted = applyBoxFit(
      BoxFit.scaleDown,
      input / grain.scale,
      rect.size,
    );
    final source = Alignment.center.inscribe(
      fitted.source * grain.scale,
      Offset.zero & input,
    );
    return (source, Alignment.center.inscribe(fitted.destination, rect));
  }

  /// The grain tiled over [rect] on [canvas] as [image] paints it in a
  /// decoration, only the tiles that reach [within] it. A tile may reach
  /// past both: the caller clips (a torn piece's plain middle,
  /// `DeckleBorder`).
  static void paintOver(Canvas canvas, Rect rect, Rect within) {
    if (rect.isEmpty) return;
    final (source, at) = _lay(rect);
    final (w, h) = (at.width, at.height);
    final paint = Paint()
      ..color = const Color.fromRGBO(0, 0, 0, opacity)
      ..filterQuality = image.filterQuality
      ..isAntiAlias = false;
    final (left, right) = (
      ((within.left - at.left) / w).floor(),
      ((within.right - at.right) / w).ceil(),
    );
    final (top, bottom) = (
      ((within.top - at.top) / h).floor(),
      ((within.bottom - at.bottom) / h).ceil(),
    );
    for (var x = left; x <= right; x++) {
      for (var y = top; y <= bottom; y++) {
        canvas.drawImageRect(
          tileImage,
          source,
          at.translate(x * w, y * h),
          paint,
        );
      }
    }
  }

  /// A paint that fills any shape within [rect] with the grain [paintOver]
  /// gives there, [on] the paper's colour if one is given: paper and grain
  /// are one draw, however many tiles the shape crosses. Where two tiles
  /// meet, a smoothed grain at a ratio that is not the tile's own blends
  /// across the seam instead of stopping at it.
  static Paint paintFor(Rect rect, {Color? on}) {
    final (source, at) = _lay(rect);
    final (sx, sy) = (at.width / source.width, at.height / source.height);
    final mode = at.size != rect.size ? TileMode.repeated : TileMode.clamp;
    final quality = image.filterQuality;
    return Paint()
      ..color = const Color.fromRGBO(0, 0, 0, opacity)
      ..filterQuality = quality
      ..colorFilter = on == null
          ? null
          : ColorFilter.mode(on, BlendMode.dstOver)
      ..shader = ImageShader(
        tileImage,
        mode,
        mode,
        Float64List.fromList([
          sx, 0, 0, 0, //
          0, sy, 0, 0, //
          0, 0, 1, 0, //
          at.left - source.left * sx, at.top - source.top * sy, 0, 1,
        ]),
        filterQuality: quality,
      );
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
    return recorder.endRecording().toImageSync(side.round(), side.round());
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
