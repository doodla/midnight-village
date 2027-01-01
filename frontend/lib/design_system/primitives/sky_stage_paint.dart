part of 'sky_stage.dart';

/// The sky: one gradient from [top] to [bottom] (the roofs), each of its
/// colours turning [from] one sky [to] the other as [turn] goes 0 to 1, the
/// bottom's first ([bottomFirst]) or the top's.
class _Sky extends CustomPainter {
  _Sky({
    required this.stripRatio,
    required this.from,
    required this.to,
    required this.bottomFirst,
    required this.top,
    required this.bottom,
    required this.turn,
  }) : super(repaint: turn);

  final double? stripRatio;
  final List<Color> from;
  final List<Color> to;
  final bool bottomFirst;
  final double top;
  final double bottom;
  final Animation<double> turn;

  @override
  void paint(Canvas canvas, Size size) => paintBands(
    canvas,
    size,
    from,
    to,
    turn.value,
    bottomFirst,
    top,
    bottom,
    stripRatio,
  );

  /// The gradient from [top] to [bottom], each colour [p] of the way [from]
  /// one sky [to] the other, the bottom's first ([bottomFirst]) or the top's.
  static void paintBands(
    Canvas canvas,
    Size size,
    List<Color> from,
    List<Color> to,
    double p,
    bool bottomFirst,
    double top,
    double bottom,
    double? stripRatio,
  ) {
    final last = from.length - 1;
    final colors = [
      for (var i = 0; i <= last; i++)
        Color.lerp(
          from[i],
          to[i],
          ((p -
                      (bottomFirst ? last - i : i) /
                          last *
                          (1 - SkyStage._bandTurns)) /
                  SkyStage._bandTurns)
              .clamp(0.0, 1.0),
        )!,
    ];
    paintSkyGradient(canvas, size, colors, top, bottom, stripRatio);
  }

  @override
  bool shouldRepaint(_Sky old) =>
      stripRatio != old.stripRatio ||
      from != old.from ||
      to != old.to ||
      bottomFirst != old.bottomFirst ||
      top != old.top ||
      bottom != old.bottom ||
      turn.value != old.turn.value;
}

/// The stage fills the screen upright. Its sky only changes down the page.
/// Draw every physical row once, including Skwasm's eight columns of dither,
/// and repeat them across the stage. The repaint boundary owns that draw.
@visibleForTesting
void paintSkyGradient(
  Canvas canvas,
  Size size,
  List<Color> colors,
  double top,
  double bottom,
  double? stripRatio,
) {
  if (size.isEmpty || !size.isFinite) return;
  final sky = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: colors,
  ).createShader(Rect.fromLTRB(0, top, size.width, bottom));
  ImageShader? strip;
  try {
    if (stripRatio != null) strip = _skyStrip(sky, size.height, stripRatio);
    canvas.drawRect(Offset.zero & size, Paint()..shader = strip ?? sky);
  } finally {
    strip?.dispose();
    sky.dispose();
  }
}

ImageShader? _skyStrip(Shader sky, double height, double ratio) {
  const width = 8;
  // At most 128 KiB of RGBA pixels per draw, even when the page is zoomed.
  if (!ratio.isFinite || ratio < 1 || height * ratio > 4096) return null;
  final rows = (height * ratio).ceil();
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..scale(ratio)
    ..drawRect(
      Rect.fromLTWH(0, 0, width / ratio, rows / ratio),
      Paint()
        ..isAntiAlias = false
        ..shader = sky,
    );
  final picture = recorder.endRecording();
  ui.Image? image;
  try {
    image = picture.toImageSync(width, rows);
    return ImageShader(
      image,
      TileMode.repeated,
      TileMode.clamp,
      Matrix4.diagonal3Values(1 / ratio, 1 / ratio, 1).storage,
      filterQuality: FilterQuality.none,
    );
  } on Exception {
    // The original gradient is still available if the image cannot be made.
    return null;
  } finally {
    image?.dispose();
    picture.dispose();
  }
}

/// The nightfall's sky: at its start the table's own evening, its ground,
/// its lantern's warm pool and its vignette as its mood paints them
/// ([Mood.paintEvening]); the pool sinks behind the roofs at [bottom] and
/// drains ([Motion.lightEbbs]) as the ground deepens to [night], its top
/// first ([Motion.nightComes]).
class _Dusk extends CustomPainter {
  _Dusk({
    required this.stripRatio,
    required this.night,
    required this.palette,
    required this.lightAt,
    required this.top,
    required this.bottom,
    required this.turn,
  }) : super(repaint: turn);

  /// How far the sky has deepened and the light ebbed, from the scene's clock.
  static Animation<(double, double)> turnOf(Animation<double> clock) => Watched(
    clock,
    (t) => (
      Motion.nightComes.transform(t.clamp(0.0, 1.0)),
      Motion.lightEbbs.transform(t.clamp(0.0, 1.0)),
    ),
  );

  final double? stripRatio;
  final List<Color> night;
  final MoodPalette palette;
  final Alignment lightAt;
  final double top;
  final double bottom;
  final Animation<(double, double)> turn;

  @override
  void paint(Canvas canvas, Size size) {
    final (deep, ebb) = turn.value;
    _Sky.paintBands(
      canvas,
      size,
      List.filled(night.length, palette.nightBase),
      night,
      deep,
      false,
      top,
      bottom,
      stripRatio,
    );
    final under = (bottom + Mood.lanternReach(size)) / size.height * 2 - 1;
    Mood.paintEvening(
      canvas,
      size,
      palette,
      at: Alignment(lightAt.x, lightAt.y + (under - lightAt.y) * ebb),
      glow: 1 - ebb * ebb,
    );
  }

  @override
  bool shouldRepaint(_Dusk old) =>
      stripRatio != old.stripRatio ||
      night != old.night ||
      palette != old.palette ||
      lightAt != old.lightAt ||
      top != old.top ||
      bottom != old.bottom ||
      turn.value != old.turn.value;
}

/// The sun's warm glow, from its centre out to its box's edge.
class _Glow extends CustomPainter {
  const _Glow(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final glow = color;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: [glow, glow.withValues(alpha: 0)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_Glow old) => color != old.color;
}
