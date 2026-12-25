part of 'sky_stage.dart';

/// The sky: one gradient from [top] to [bottom] (the roofs), each of its
/// colours turning [from] one sky [to] the other as [turn] goes 0 to 1, the
/// bottom's first ([bottomFirst]) or the top's.
class _Sky extends CustomPainter {
  _Sky({
    required this.from,
    required this.to,
    required this.bottomFirst,
    required this.top,
    required this.bottom,
    required this.turn,
  }) : super(repaint: turn);

  final List<Color> from;
  final List<Color> to;
  final bool bottomFirst;
  final double top;
  final double bottom;
  final Animation<double> turn;

  @override
  void paint(Canvas canvas, Size size) =>
      paintBands(canvas, size, from, to, turn.value, bottomFirst, top, bottom);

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
    final shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: colors,
    ).createShader(Rect.fromLTRB(0, top, size.width, bottom));
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_Sky old) =>
      from != old.from ||
      to != old.to ||
      bottomFirst != old.bottomFirst ||
      top != old.top ||
      bottom != old.bottom ||
      turn.value != old.turn.value;
}

/// The nightfall's sky: at its start the table's own evening, its ground,
/// its lantern's warm pool and its vignette as its mood paints them
/// ([Mood.paintEvening]); the pool sinks behind the roofs at [bottom] and
/// drains ([Motion.lightEbbs]) as the ground deepens to [night], its top
/// first ([Motion.nightComes]).
class _Dusk extends CustomPainter {
  _Dusk({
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
