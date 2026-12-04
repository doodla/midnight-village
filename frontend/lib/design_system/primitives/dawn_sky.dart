import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'art_picture.dart';

/// The dawn's stage (night board 06 to talk 08), drawn under both screens
/// while their parts fold away and stand up: the night's sky turns to the
/// day's, one painted gradient, its bottom first; the moon sets behind the
/// village's roofs in clear sky; the sun, a quarter of the stage wide, its
/// glow round it and its paper shadow under it, climbs from behind them and
/// comes to rest in the talk's header as its still sun ([sunAtRest]) before
/// the header stands. Drawn on the change's one [clock], 0 to 1.
///
/// The stage is laid out on a 390 x 844 phone and covers any other, anchored
/// at its bottom centre, so the roofs meet the bottom edge on every phone.
/// Each picture is decoded at its box on that phone ([art]), the boxes the
/// talk decodes ahead (`ArtAhead.talk`). Each disc is drawn once and moved
/// as it is: a frame repaints only the sky while it turns.
class DawnSky extends StatelessWidget {
  const DawnSky({super.key, required this.clock});

  final Animation<double> clock;

  static const design = Size(390, 844);

  /// The roofs: the dawn gallows' canvas laid this far left at this scale.
  static const _roofsLeft = -434.5;
  static const _roofsScale = 1.1;
  static const _roofs = ['roofs_mid', 'roofs_near'];

  /// Below this line the roofs cover the stage from side to side: a picture
  /// whose box lies under it is out of sight.
  static const roofLine = 512.0;

  /// One disc at a time: the moon is under the [roofLine] when it is gone,
  /// the sun under it when it starts, and the sun starts as the moon goes.
  static const moonGone = 0.33;

  /// How far under the [roofLine] a disc's box is where its path ends or
  /// starts: out of sight for a frame (16 ms) either side of [moonGone].
  static const _behind = 120.0;

  /// The moon sinks along this path, this wide, its top left this far up and
  /// left of its point, turning [_moonTurn] degrees as it goes.
  static const _moonPath = [
    Offset(292, 150),
    Offset(350, 190),
    Offset(372, roofLine + 72 + _behind),
  ];
  static const _moonWidth = 144.0;
  static const _moonCorner = Offset(72, 72);
  static const _moonTurn = 18.0;
  static const _moonSets = Interval(0, moonGone, curve: Motion.fall);

  /// The sun climbs from behind the roofs, turning from [_sunTurn] degrees to
  /// upright, and is at rest by [sunRests], growing small on its way there.
  static const _sunPath = [
    Offset(40, roofLine + _sunWidth + _behind),
    Offset(70, 120),
    Offset(205, 104),
  ];
  static const _sunWidth = 390 / 4;
  static const _sunTurn = -24.0;
  static const sunRests = 0.76;
  static const _sunRises = Interval(moonGone, sunRests, curve: Motion.climb);
  static const _sunSettles = Interval(0.5, sunRests, curve: Motion.turnOfSky);

  /// The day's sky comes in over this stretch, each band of the gradient
  /// over [_bandTurns] of it, the bottom one first.
  static const _dayBreaks = Interval(0.18, 0.52, curve: Motion.turnOfSky);
  static const _bandTurns = 0.6;

  /// The talk's still sun: [Sizes.stillSun] wide, centred across a screen
  /// of [width] on the top edge of its header's paper (`ClockBanner`), below
  /// the [top] of the screen the phone keeps clear.
  static Rect sunAtRest(double width, double top) => Rect.fromCenter(
    center: Offset(width / 2, top + Space.lg),
    width: Sizes.stillSun,
    height: Sizes.stillSun,
  );

  /// The sun as the talk's header draws it at rest, [Sizes.stillSun] wide,
  /// decoded at the stage's box (one picture for both).
  static Widget stillSun(BuildContext context) => SizedBox.square(
    dimension: Sizes.stillSun,
    child: ArtPicture(
      context.skin.art.dawn(DawnPiece.sun),
      decodeAt: const Size.square(_sunWidth),
    ),
  );

  /// Every picture of the stage and the box it is decoded at.
  static List<(ArtImage, Size)> art(Skin skin) {
    final art = skin.art;
    final dawn = art.layeredScene(LayeredSceneId.dawnGallows);
    final night = art.layeredScene(LayeredSceneId.nightVillage);
    final moon = _layer(night, 'moon');
    return [
      (art.layer(LayeredSceneId.nightVillage, moon), _moonBox(moon)),
      (art.dawn(DawnPiece.sun), const Size.square(_sunWidth)),
      for (final name in _roofs)
        (
          art.layer(LayeredSceneId.dawnGallows, _layer(dawn, name)),
          _layer(dawn, name).size * _roofsScale,
        ),
    ];
  }

  static SceneLayer _layer(LayeredScene scene, String file) =>
      scene.files.firstWhere((layer) => layer.file == file);

  static Size _moonBox(SceneLayer moon) =>
      Size(_moonWidth, _moonWidth * moon.size.height / moon.size.width);

  static Offset _bezier(List<Offset> path, double u) =>
      path[0] * ((1 - u) * (1 - u)) +
      path[1] * (2 * (1 - u) * u) +
      path[2] * (u * u);

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final pictures = art(skin);
    final parts = skin.parts;
    final top = MediaQuery.paddingOf(context).top;
    return LayoutBuilder(
      builder: (context, constraints) {
        final screen = constraints.biggest;
        final scale = math.max(
          screen.width / design.width,
          screen.height / design.height,
        );
        final origin = Offset(
          (screen.width - design.width * scale) / 2,
          screen.height - design.height * scale,
        );
        Rect place(Rect rect) =>
            (origin + rect.topLeft * scale) & rect.size * scale;
        final rest = sunAtRest(screen.width, top);
        final restIn = Rect.fromCenter(
          center: (rest.center - origin) / scale,
          width: rest.width / scale,
          height: rest.height / scale,
        );
        final dawn = skin.art.layeredScene(LayeredSceneId.dawnGallows);
        final sky = _Sky(
          night: parts.nightSky,
          day: parts.dawnSky,
          top: origin.dy,
          bottom: origin.dy + roofLine * scale,
          turn: _Watch(clock, _dayBreaks.transform),
        );
        final sun = pictures[1];
        final sunBox = sun.$2 * scale;
        final reach = parts.sunGlowReach;
        final inset = sunBox.bottomRight(Offset.zero) * ((reach - 1) / 2);
        final cast = sunBox
            .bottomRight(Offset.zero)
            .scale(parts.sunCast.dx, parts.sunCast.dy);
        final settles = _Watch(clock, (t) => 1 - _sunSettles.transform(t));
        return Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(child: CustomPaint(painter: sky)),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: _Watch(clock, (t) => t < moonGone),
              builder: (context, moonUp, _) => moonUp
                  ? _Drift(
                      clock: clock,
                      size: pictures[0].$2 * scale,
                      at: (t) => _moonAt(t, pictures[0].$2, place),
                      child: ArtPicture(
                        pictures[0].$1,
                        decodeAt: pictures[0].$2,
                      ),
                    )
                  : _Drift(
                      clock: clock,
                      size: sunBox * reach,
                      at: (t) =>
                          _sunAt(t, place, restIn, sunBox * reach, reach),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _Glow(parts.sunGlow, settles),
                            ),
                          ),
                          Positioned.fromRect(
                            rect: (inset + cast) & sunBox,
                            child: ArtPicture(
                              sun.$1,
                              decodeAt: sun.$2,
                              tint: parts.sunShadow,
                              opacity: settles,
                            ),
                          ),
                          Positioned.fromRect(
                            rect: inset & sunBox,
                            child: ArtPicture(sun.$1, decodeAt: sun.$2),
                          ),
                        ],
                      ),
                    ),
            ),
            // Cut to the stage inside their own picture: no clip layer.
            Positioned.fill(
              child: RepaintBoundary(
                child: ClipRect(
                  child: Stack(
                    children: [
                      for (final (i, name) in _roofs.indexed)
                        Positioned.fromRect(
                          rect: place(
                            Offset(
                                  _roofsLeft +
                                      _layer(dawn, name).anchor.dx *
                                          _roofsScale,
                                  _layer(dawn, name).anchor.dy * _roofsScale,
                                ) &
                                pictures[2 + i].$2,
                          ),
                          child: ArtPicture(
                            pictures[2 + i].$1,
                            decodeAt: pictures[2 + i].$2,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// The moon at [t]: turned about its centre and moved to its place.
  static Matrix4 _moonAt(double t, Size box, Rect Function(Rect) place) {
    final u = _moonSets.transform(t.clamp(0.0, 1.0));
    final rect = place((_bezier(_moonPath, u) - _moonCorner) & box);
    return _turned(rect, rect.size, _degrees(u * _moonTurn));
  }

  /// The sun at [t]: its box of [size] (the disc with its glow round it,
  /// [reach] times as wide) turned, grown or shrunk, and moved to its place.
  static Matrix4 _sunAt(
    double t,
    Rect Function(Rect) place,
    Rect rest,
    Size size,
    double reach,
  ) {
    final u = _sunRises.transform(t.clamp(moonGone, 1.0));
    final k = _sunSettles.transform(t.clamp(0.0, 1.0));
    final path = [
      _sunPath[0],
      _sunPath[1],
      Offset.lerp(_sunPath[2], rest.center, k)!,
    ];
    final width = _sunWidth + (rest.width - _sunWidth) * k;
    final disc = place(
      Rect.fromCenter(center: _bezier(path, u), width: width, height: width),
    );
    return _turned(
      Rect.fromCenter(
        center: disc.center,
        width: disc.width * reach,
        height: disc.height * reach,
      ),
      size,
      _degrees(_sunTurn * (1 - u)),
    );
  }

  /// A box of [size] drawn at [rect], turned [angle] about its centre.
  static Matrix4 _turned(Rect rect, Size size, double angle) =>
      Matrix4.translationValues(rect.center.dx, rect.center.dy, 0)
        ..rotateZ(angle)
        ..scaleByDouble(
          rect.width / size.width,
          rect.height / size.height,
          1,
          1,
        )
        ..translateByDouble(-size.width / 2, -size.height / 2, 0, 1);

  static double _degrees(double degrees) => degrees * math.pi / 180;
}

/// What [_of] makes of [_clock] now, telling its listeners only when that
/// changes: what is drawn from it paints again only then.
class _Watch<T> extends Animation<T>
    with
        AnimationLazyListenerMixin,
        AnimationLocalListenersMixin,
        AnimationLocalStatusListenersMixin {
  _Watch(this._clock, this._of) : _value = _of(_clock.value);

  final Animation<double> _clock;
  final T Function(double t) _of;
  T _value;

  @override
  T get value => isListening ? _value : _of(_clock.value);

  @override
  AnimationStatus get status => _clock.status;

  void _tick() {
    final now = _of(_clock.value);
    if (now == _value) return;
    _value = now;
    notifyListeners();
  }

  @override
  void didStartListening() {
    _value = _of(_clock.value);
    _clock
      ..addListener(_tick)
      ..addStatusListener(notifyStatusListeners);
  }

  @override
  void didStopListening() {
    _clock
      ..removeListener(_tick)
      ..removeStatusListener(notifyStatusListeners);
  }
}

/// The sky: one gradient from [top] to [bottom] (the roofs), each of its
/// colours turning from [night] to [day] as [turn] goes 0 to 1, the bottom's
/// first.
class _Sky extends CustomPainter {
  _Sky({
    required this.night,
    required this.day,
    required this.top,
    required this.bottom,
    required this.turn,
  }) : super(repaint: turn);

  final List<Color> night;
  final List<Color> day;
  final double top;
  final double bottom;
  final Animation<double> turn;

  @override
  void paint(Canvas canvas, Size size) {
    final p = turn.value;
    final last = night.length - 1;
    final colors = [
      for (var i = 0; i <= last; i++)
        Color.lerp(
          night[i],
          day[i],
          ((p - (last - i) / last * (1 - DawnSky._bandTurns)) /
                  DawnSky._bandTurns)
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
      night != old.night ||
      day != old.day ||
      top != old.top ||
      bottom != old.bottom ||
      turn.value != old.turn.value;
}

/// The sun's warm glow, from its centre out to its box's edge, as strong as
/// [strength] says.
class _Glow extends CustomPainter {
  _Glow(this.color, this.strength) : super(repaint: strength);

  final Color color;
  final Animation<double> strength;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final glow = color.withValues(alpha: color.a * strength.value);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: [glow, glow.withValues(alpha: 0)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_Glow old) =>
      color != old.color || strength.value != old.strength.value;
}

/// [child], [size] big and drawn once on its own layer, moved where [at]
/// says for the clock's value: a frame moves it and paints nothing again.
class _Drift extends SingleChildRenderObjectWidget {
  _Drift({
    required this.clock,
    required this.size,
    required this.at,
    required Widget child,
  }) : super(
         child: RepaintBoundary(
           child: SizedBox.fromSize(size: size, child: child),
         ),
       );

  final Animation<double> clock;
  final Size size;
  final Matrix4 Function(double t) at;

  @override
  _RenderDrift createRenderObject(BuildContext context) =>
      _RenderDrift(clock, at);

  @override
  void updateRenderObject(BuildContext context, _RenderDrift renderObject) {
    renderObject
      ..clock = clock
      ..at = at;
  }
}

class _RenderDrift extends RenderProxyBox {
  _RenderDrift(this._clock, this._at);

  Animation<double> _clock;
  set clock(Animation<double> clock) {
    if (clock == _clock) return;
    if (attached) _clock.removeListener(markNeedsPaint);
    _clock = clock;
    if (attached) _clock.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  Matrix4 Function(double t) _at;
  set at(Matrix4 Function(double t) at) {
    _at = at;
    markNeedsPaint();
  }

  final _layer = LayerHandle<TransformLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _clock.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _clock.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
  }

  @override
  void performLayout() {
    child!.layout(const BoxConstraints(), parentUsesSize: true);
    size = constraints.biggest;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      false;

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(_at(_clock.value));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _layer.layer = context.pushTransform(
      needsCompositing,
      offset,
      _at(_clock.value),
      super.paint,
      oldLayer: _layer.layer,
    );
  }
}
