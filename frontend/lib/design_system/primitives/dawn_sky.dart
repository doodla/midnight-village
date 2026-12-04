import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'art_picture.dart';

/// The dawn's stage (night board 06 to talk 08), drawn under both screens
/// while their parts fold away and stand up: the night's sky gives way to
/// the day's, the moon sinks behind the village's roofs, the sun climbs from
/// behind them and comes to rest in the talk's header as its still sun
/// ([sunAtRest]). Drawn on the change's one [clock], 0 to 1, which holds at
/// [Motion.dawnHold]: the picture it holds on is the moon gone, the sky turned
/// and the sun mid-arc, the roofs under the sky band.
///
/// The stage is laid out on a 390 x 844 phone and covers any other, anchored
/// at its bottom centre, so the roofs meet the bottom edge on every phone.
/// Each picture is decoded at its box on that phone ([art]), the boxes the
/// talk decodes ahead (`ArtAhead.talk`).
class DawnSky extends StatelessWidget {
  const DawnSky({super.key, required this.clock});

  final Animation<double> clock;

  static const design = Size(390, 844);

  /// The sky band, wider than the phone on both sides; the roofs cover its
  /// foot.
  static const _sky = Rect.fromLTWH(-110, 0, 610, 470);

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
  /// upright; from the hold it goes on to its place at rest, growing small.
  static const _sunPath = [
    Offset(40, roofLine + _sunWidth / 2 + _behind),
    Offset(70, 120),
    Offset(205, 104),
  ];
  static const _sunWidth = 164.0;
  static const _sunTurn = -24.0;
  static const _sunRises = Interval(moonGone, 1, curve: Motion.climb);
  static const _sunSettles = Interval(
    Motion.dawnHold,
    1,
    curve: Motion.turnOfSky,
  );

  /// The day's sky shows through over this stretch.
  static const _dayBreaks = Interval(0.21, 0.5, curve: Motion.turnOfSky);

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
      (art.dawn(DawnPiece.nightSky), _sky.size),
      (
        art.layer(LayeredSceneId.dawnGallows, _layer(dawn, 'sky_plate')),
        _sky.size,
      ),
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
    final top = MediaQuery.paddingOf(context).top;
    return ColoredBox(
      color: skin.night.ground,
      child: LayoutBuilder(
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
          Widget picture(
            (ArtImage, Size) entry,
            Rect rect, {
            Animation<double>? opacity,
          }) => Positioned.fromRect(
            rect: place(rect),
            child: ArtPicture(entry.$1, decodeAt: entry.$2, opacity: opacity),
          );
          final rest = sunAtRest(screen.width, top);
          final restIn = Rect.fromCenter(
            center: (rest.center - origin) / scale,
            width: rest.width / scale,
            height: rest.height / scale,
          );
          final dawn = skin.art.layeredScene(LayeredSceneId.dawnGallows);
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              picture(pictures[0], _sky),
              picture(
                pictures[1],
                _sky,
                opacity: clock.drive(CurveTween(curve: _dayBreaks)),
              ),
              AnimatedBuilder(
                animation: clock,
                builder: (context, _) => Stack(
                  children: [
                    ..._moon(pictures[2], place),
                    ..._sun(pictures[3], place, restIn),
                  ],
                ),
              ),
              for (final (i, name) in _roofs.indexed)
                picture(
                  pictures[4 + i],
                  Offset(
                        _roofsLeft + _layer(dawn, name).anchor.dx * _roofsScale,
                        _layer(dawn, name).anchor.dy * _roofsScale,
                      ) &
                      pictures[4 + i].$2,
                ),
            ],
          );
        },
      ),
    );
  }

  Iterable<Widget> _moon(
    (ArtImage, Size) moon,
    Rect Function(Rect) place,
  ) sync* {
    final t = clock.value.clamp(0.0, 1.0);
    if (t >= moonGone) return;
    final u = _moonSets.transform(t);
    final at = _bezier(_moonPath, u) - _moonCorner;
    yield Positioned.fromRect(
      rect: place(at & moon.$2),
      child: Transform.rotate(
        angle: _degrees(u * _moonTurn),
        child: ArtPicture(moon.$1, decodeAt: moon.$2),
      ),
    );
  }

  Iterable<Widget> _sun(
    (ArtImage, Size) sun,
    Rect Function(Rect) place,
    Rect rest,
  ) sync* {
    final t = clock.value.clamp(0.0, 1.0);
    if (t < moonGone) return;
    final u = _sunRises.transform(t);
    final k = _sunSettles.transform(t);
    final path = [
      _sunPath[0],
      _sunPath[1],
      Offset.lerp(_sunPath[2], rest.center, k)!,
    ];
    final width = _sunWidth + (rest.width - _sunWidth) * k;
    yield Positioned.fromRect(
      rect: place(
        Rect.fromCenter(center: _bezier(path, u), width: width, height: width),
      ),
      child: Transform.rotate(
        angle: _degrees(_sunTurn * (1 - u)),
        child: ArtPicture(sun.$1, decodeAt: sun.$2),
      ),
    );
  }

  static double _degrees(double degrees) => degrees * math.pi / 180;
}
