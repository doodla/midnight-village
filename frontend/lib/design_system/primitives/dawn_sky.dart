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
/// rests where the talk's board stands up in front of it: one disc at a
/// time, and none of the dawn's is left when the talk is up. Drawn on the
/// change's one [clock], 0 to 1.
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
  /// the sun under it when it starts, and the sun starts after the moon
  /// goes ([Motion.moonSets], [Motion.sunRises]).
  static final moonGone = Motion.moonSets.end;

  /// How far under the [roofLine] a disc's box is where its path ends or
  /// starts: out of sight for some frames (16 ms) as it eases to its end.
  static const _behind = 20.0;

  /// The moon's centre sinks from [_moonFrom] by [_moonVia] to [_moonTo]
  /// across, under the [roofLine], turning [_moonTurn] degrees as it goes.
  static const _moonFrom = Offset(292, 159);
  static const _moonVia = Offset(350, 199);
  static const _moonTo = 372.0;
  static const _moonTurn = 18.0;

  /// The sun climbs from behind the roofs on its arc, turning from
  /// [_sunTurn] degrees to upright, and rests in the sky, with its glow,
  /// where the talk's board (its waiting frame's too) stands in front of it
  /// on every phone: below the header, above the foot. It is drawn until the
  /// board has covered it ([Motion.sunCovered]), and nothing is done to it to
  /// make it go.
  static const _sunPath = [
    Offset(40, roofLine + _sunWidth + _behind),
    Offset(70, sunRest),
    Offset(195, sunRest),
  ];
  static const sunRest = 350.0;
  static const _sunWidth = 390 / 4;
  static const _sunTurn = -24.0;

  /// Each band of the day's gradient comes in over [_bandTurns] of
  /// [Motion.dayBreaks], the bottom one first.
  static const _bandTurns = 0.6;

  /// Every picture of the stage and the box it is decoded at.
  static List<(ArtImage, Size)> art(Skin skin) {
    final art = skin.art;
    final dawn = art.layeredScene(LayeredSceneId.dawnGallows);
    final night = art.layeredScene(LayeredSceneId.nightVillage);
    final moon = _layer(night, 'moon');
    return [
      (art.layer(LayeredSceneId.nightVillage, moon), _moonBox(night, moon)),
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

  /// The moon as big as the night's ground draws it on a phone the stage's
  /// width (the village across it): the one size, the night village's. On
  /// any phone it is drawn as wide a share of the window as there, where
  /// the stage, covering a taller phone, is scaled more.
  static Size _moonBox(LayeredScene night, SceneLayer moon) =>
      moon.size * (design.width / night.canvas.width);

  static Offset _bezier(List<Offset> path, double u) =>
      path[0] * ((1 - u) * (1 - u)) +
      path[1] * (2 * (1 - u) * u) +
      path[2] * (u * u);

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final pictures = art(skin);
    final parts = skin.parts;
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
        final dawn = skin.art.layeredScene(LayeredSceneId.dawnGallows);
        final sky = _Sky(
          night: parts.nightSky,
          day: parts.dawnSky,
          top: origin.dy,
          bottom: origin.dy + roofLine * scale,
          turn: _Watch(clock, Motion.dayBreaks.transform),
        );
        final moon = pictures[0];
        final moonBox = moon.$2 * (screen.width / design.width / scale);
        final sun = pictures[1];
        final sunBox = sun.$2 * scale;
        final reach = parts.sunGlowReach;
        final inset = sunBox.bottomRight(Offset.zero) * ((reach - 1) / 2);
        final cast = sunBox
            .bottomRight(Offset.zero)
            .scale(parts.sunCast.dx, parts.sunCast.dy);
        return Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(child: CustomPaint(painter: sky)),
            ),
            ValueListenableBuilder<_Disc>(
              valueListenable: _Watch(clock, _Disc.at),
              builder: (context, disc, _) => switch (disc) {
                _Disc.moon => _Drift(
                  clock: clock,
                  size: moonBox * scale,
                  at: (t) => _moonAt(t, moonBox, place),
                  child: ArtPicture(moon.$1, decodeAt: moon.$2),
                ),
                _Disc.sun => _Drift(
                  clock: clock,
                  size: sunBox * reach,
                  at: (t) => _sunAt(t, place, sunBox * reach, reach),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(painter: _Glow(parts.sunGlow)),
                      ),
                      Positioned.fromRect(
                        rect: (inset + cast) & sunBox,
                        child: ArtPicture(
                          sun.$1,
                          decodeAt: sun.$2,
                          tint: parts.sunShadow,
                        ),
                      ),
                      Positioned.fromRect(
                        rect: inset & sunBox,
                        child: ArtPicture(sun.$1, decodeAt: sun.$2),
                      ),
                    ],
                  ),
                ),
                _Disc.none => const SizedBox.shrink(),
              },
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
    final u = Motion.moonSets.transform(t.clamp(0.0, 1.0));
    final path = [
      _moonFrom,
      _moonVia,
      Offset(_moonTo, roofLine + box.height / 2 + _behind),
    ];
    final rect = place(
      Rect.fromCenter(
        center: _bezier(path, u),
        width: box.width,
        height: box.height,
      ),
    );
    return _turned(rect, rect.size, _degrees(u * _moonTurn));
  }

  /// The sun at [t]: its box of [size] (the disc with its glow round it,
  /// [reach] times as wide) turned and moved to its place.
  static Matrix4 _sunAt(
    double t,
    Rect Function(Rect) place,
    Size size,
    double reach,
  ) {
    final u = Motion.sunRises.transform(t.clamp(0.0, 1.0));
    final disc = place(
      Rect.fromCenter(
        center: _bezier(_sunPath, u),
        width: _sunWidth,
        height: _sunWidth,
      ),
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

/// Which disc the stage draws at a moment: the moon till it has set, the
/// sun from its rise till the board covers it, and none between or after
/// (nothing to move or paint).
enum _Disc {
  moon,
  sun,
  none;

  static _Disc at(double t) => t < DawnSky.moonGone
      ? moon
      : t >= Motion.sunRises.begin && t < Motion.sunCovered
      ? sun
      : none;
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
