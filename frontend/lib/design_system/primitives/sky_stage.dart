import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWasm;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../feel/watched.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/mood_palette.dart';
import '../skin/paper_parts.dart';
import '../skin/skin.dart';
import '../village/friend_house.dart';
import 'art_picture.dart';
import 'layered_art.dart' show SceneGeometry, SceneLead;
import 'mood.dart';
import 'screen_frame.dart' show ScreenFrame;

part 'sky_stage_drift.dart';
part 'sky_stage_dusk.dart';
part 'sky_stage_paint.dart';
part 'sky_stage_street.dart';

/// Which way the sky turns ([SkyStage]).
enum SkyTurn {
  /// The night board (06) to the talk (08): the moon sets, the sky turns to
  /// day from its bottom, the sun rises.
  dawn,

  /// The deal (02 or 03) to the card (04, or the night board): the table's
  /// evening ebbs, the sky turns to night from its top, the moon rises.
  nightfall,

  /// The talk (08) to the vote (09): the day goes on, the sun steps a short
  /// way along its arc.
  afternoon,

  /// The vote (09) to the end board (10): the sun sets behind the roofs, the
  /// sky reddens, and the village goes to the end board's band
  /// ([SkyHome]), which takes over once it is home.
  dusk,

  /// The end board (10) back to the table (02), Play again: the table's own
  /// evening, and the friends' windows on the hill light again. No disc.
  evening,
}

/// Where the nightfall's moon ends ([SkyStage.home]).
enum MoonHome {
  /// At its rest, where the arriving screen's main piece (04's card) stands
  /// in front of it; no longer drawn once covered.
  covered,

  /// The night board's own moon under its header (its ground, [Mood]).
  ground,

  /// The moon of the village backdrop 04 and its waiting frame draw
  /// ([ScreenFrame.topStands]).
  backdrop,
}

/// The stage of a turn of the sky ([turn]), drawn under both screens while
/// their parts fold away and stand up: the sky turns from the leaving
/// screen's to the arriving one's, one painted gradient. At the dawn the
/// moon sets behind the village's roofs in clear sky. At the nightfall the
/// sky starts as the table's own evening and its last light ebbs; there is
/// no sun. The arriving disc, its own size, climbs from behind the roofs
/// and rests where the arriving screen's main piece (the talk's board, the
/// card) stands up in front of it: one disc at a time, and none is left when
/// the arriving screen is up. With nothing to stand over the moon (the
/// night board, or 04's waiting frame: [home]) it goes on to that screen's
/// own moon and ends there, as the screen's ground brings its own; the
/// waiting frame's own moon is led by it all the way ([SceneLead]).
/// The sun, a quarter of the stage wide, has its glow round it and its paper
/// shadow under it. Drawn on the change's one [clock], 0 to 1.
///
/// On the hill behind the roofs stand the friends' houses ([homes], in seat
/// order): their windows go dark one after another at the nightfall and light
/// again at the dawn.
///
/// The afternoon has no turn of the sky: the sun steps on from its rest to
/// rest again a little further, where the vote's board stands over it. At
/// the dusk the scene is the end board's own, drawn big (the sky's picture,
/// the far hills, the birds, the roofs): the sun sets behind it as the sky
/// reddens under the skin's dusk and the birds come, and all of it goes, as
/// one, to where the end board draws it in its band ([band]); the band
/// takes over there, drawn the same, and the gallows fade in on its skyline.
///
/// The stage is laid out on a 390 x 844 phone and covers any other, anchored
/// at its bottom centre, so the roofs meet the bottom edge on every phone.
/// Each picture is decoded at its box on that phone ([art]), the boxes the
/// talk decodes ahead (`ArtAhead.talk`). Each disc is drawn once and moved
/// as it is: a frame repaints only the sky while it turns.
class SkyStage extends StatelessWidget {
  const SkyStage({
    super.key,
    required this.clock,
    required this.turn,
    this.home = MoonHome.covered,
    this.band,
    this.homes = const [],
    this.homesGo = false,
  });

  final Animation<double> clock;
  final SkyTurn turn;
  final MoonHome home;

  /// Where the dusk's village lands: the end board's band.
  final SkyHome? band;

  /// The houses on the hill at the nightfall, the dawn and in the evening, and
  /// who is home.
  final List<HouseLight> homes;

  /// The arriving screen stands up with a village of its own: the houses go
  /// out as it does ([Motion.housesGo]).
  final bool homesGo;

  static const design = Size(390, 844);

  /// The night village's moon: on its way to 04's village ([MoonHome.backdrop])
  /// the stage's moon leads that village's own ([SceneLead]).
  static const moonLayer = 'moon';

  /// The roofs: the dawn gallows' canvas laid this far left at this scale.
  static const _roofsLeft = -434.5;
  static const _roofsScale = 1.1;
  static const _roofs = ['roofs_mid', 'roofs_near'];

  /// The dusk's scene, back to front: the end board's band, its sun's slot
  /// (the stage's own disc and dusk) after the sky's picture.
  static const _scene = [
    'sky_plate',
    'hills_far',
    'birds',
    'roofs_mid',
    'roofs_near',
  ];

  /// Below this line the roofs cover the stage from side to side: a picture
  /// whose box lies under it is out of sight.
  static const roofLine = 512.0;

  /// The roofs are higher on the left, where the nightfall's moon comes up:
  /// below this line they cover the stage's left half.
  static const leftRoofLine = 472.0;

  /// The hill behind them, at the nightfall and the dawn, reaches no
  /// higher than this: above it only the friends' houses stand in the sky.
  static const hillTop = 428.0;

  /// One disc at a time: at the dawn the moon is under the [roofLine] when
  /// it is gone, the sun under it when it starts, and that starts after the
  /// moon goes ([Motion.moonSets], [Motion.sunRises]).
  static final moonGone = Motion.moonSets.end;

  /// How far under the [roofLine] a disc's box is where its path ends or
  /// starts: out of sight for some frames (16 ms) as it eases to its end.
  static const _behind = 20.0;

  /// How far under the [leftRoofLine] the nightfall's turned moon starts:
  /// out of sight for its first frame, then straight out from behind the hill.
  static const _under = 6.0;

  /// At the dawn the moon's centre sinks from [_moonFrom] by [_moonVia] to
  /// [_moonTo] across, under the [roofLine], turning [_moonTurn] degrees as
  /// it goes. At the nightfall it climbs from [_moonUp] across, just under
  /// the [leftRoofLine], turned [_moonTurn] degrees back, on a high arc by
  /// [_moonUpVia] that tops out a little above its rest and eases down into
  /// it, upright at [sunRest], where the card stands in front of it.
  static const _moonFrom = Offset(292, 159);
  static const _moonVia = Offset(350, 199);
  static const _moonTo = 372.0;
  static const _moonTurn = 18.0;
  static const _moonUp = 30.0;
  static const _moonUpVia = Offset(36, 250);

  /// The sun climbs at the dawn from behind the roofs on its arc, turning
  /// from [_sunTurn] degrees to upright, and rests in the sky, with its
  /// glow, where the talk's board (its waiting frame's too) stands in front
  /// of it on every phone: below the header, above the foot. It is drawn
  /// until the board has covered it ([Motion.sunCovered]), and nothing is
  /// done to it to make it go. The nightfall's moon rests there too.
  static const _sunPath = [
    Offset(40, roofLine + _sunWidth + _behind),
    Offset(70, sunRest),
    Offset(195, sunRest),
  ];
  static const sunRest = 350.0;

  /// At the afternoon the sun steps from its rest a little way along a low
  /// arc to [sunOn], the same height, where the vote's board stands over it
  /// on every phone. At the dusk it sets from there behind the roofs, a whole
  /// disc under the [roofLine] at its end, so its glow is gone with it before
  /// the roofs' foot rises past it ([Motion.duskHome]), and turns as it rose.
  static const sunOn = Offset(285, sunRest);
  static const _sunSteps = [Offset(195, sunRest), Offset(240, 335), sunOn];
  static const _sunSets = [
    sunOn,
    Offset(330, 380),
    Offset(335, roofLine + _sunWidth + _behind),
  ];
  static const _sunWidth = 390 / 4;
  static const _sunTurn = -24.0;

  /// Each band of the gradient turns over [_bandTurns] of the sky's turn:
  /// at the dawn the bottom one first, at the nightfall the top one.
  static const _bandTurns = 0.6;

  /// Where the arriving screen draws its moon ([home]) on a screen of
  /// [size] whose top [safeTop] is under the system's bar: the night board's
  /// ground ([Mood]) or 04's backdrop; null when the moon is [MoonHome.covered].
  static Rect? homeOf(Skin skin, MoonHome home, Size size, double safeTop) {
    final night = skin.art.layeredScene(LayeredSceneId.nightVillage);
    final moon = _layer(night, moonLayer);
    final box = switch (home) {
      MoonHome.covered => null,
      MoonHome.ground => Mood.sceneBox(MoodKind.night, size),
      MoonHome.backdrop =>
        Offset.zero &
            Size(size.width, ScreenFrame.standingHeight(size, safeTop)),
    };
    if (box == null) return null;
    return SceneGeometry.cover(
      night,
      box.size,
    ).rect(moon.anchor, moon.size).shift(box.topLeft);
  }

  /// Every picture of the stage and the box it is decoded at.
  static List<(ArtImage, Size)> art(Skin skin) {
    final pictures = _Pictures.of(skin);
    return [
      pictures.moon,
      pictures.sun,
      ...pictures.scene.values,
      ..._FarStreet.art(skin),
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
    final pictures = _Pictures.of(skin);
    final parts = skin.parts;
    final safeTop = MediaQuery.paddingOf(context).top;
    // Skwasm defers toImageSync to the drawing thread. CanvasKit reads
    // pixels on the page thread. It and native apps paint the gradient directly.
    final stripRatio = kIsWasm ? MediaQuery.devicePixelRatioOf(context) : null;
    final lead = home == MoonHome.backdrop ? SceneLead.linkOf(context) : null;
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
        final top = origin.dy;
        final bottom = origin.dy + roofLine * scale;
        final CustomPainter sky = switch (turn) {
          SkyTurn.dawn => _Sky(
            stripRatio: stripRatio,
            from: parts.nightSky,
            to: parts.dawnSky,
            bottomFirst: true,
            top: top,
            bottom: bottom,
            turn: Watched(clock, Motion.dayBreaks.transform),
          ),
          SkyTurn.nightfall => _Dusk(
            stripRatio: stripRatio,
            night: parts.nightSky,
            palette: skin.mood,
            lightAt: skin.mood.lanternHighAt,
            top: top,
            bottom: bottom,
            turn: _Dusk.turnOf(clock),
          ),
          SkyTurn.evening => _Dusk(
            stripRatio: stripRatio,
            night: parts.nightSky,
            palette: skin.mood,
            lightAt: skin.mood.lanternHighAt,
            top: top,
            bottom: bottom,
            turn: const AlwaysStoppedAnimation((0, 0)),
          ),
          SkyTurn.afternoon || SkyTurn.dusk => _Sky(
            stripRatio: stripRatio,
            from: parts.dawnSky,
            to: parts.dawnSky,
            bottomFirst: true,
            top: top,
            bottom: bottom,
            turn: kAlwaysCompleteAnimation,
          ),
        };
        final rest = homeOf(skin, home, screen, safeTop);
        final moon = pictures.moon;
        final moonBox = moon.$2 * (screen.width / design.width / scale);
        final sun = pictures.sun;
        final sunBox = sun.$2 * scale;
        final reach = parts.sunGlowReach;
        final inset = sunBox.bottomRight(Offset.zero) * ((reach - 1) / 2);
        final cast = sunBox
            .bottomRight(Offset.zero)
            .scale(parts.sunCast.dx, parts.sunCast.dy);
        final disc = ValueListenableBuilder<_Disc>(
          valueListenable: Watched(
            clock,
            (t) => _Disc.at(turn, t, covered: rest == null),
          ),
          builder: (context, disc, _) => switch (disc) {
            _Disc.moon => _Drift(
              clock: _during(
                clock,
                turn == SkyTurn.dawn ? Motion.moonSets : Motion.moonRises,
                until: turn == SkyTurn.nightfall && rest != null
                    ? Motion.moonHome.end
                    : null,
              ),
              size: moonBox * scale,
              at: (t) => _moonAt(turn, t, moonBox, place, rest),
              child: switch (lead) {
                final link? => CompositedTransformTarget(
                  link: link,
                  child: ArtPicture(moon.$1, decodeAt: moon.$2),
                ),
                null => ArtPicture(moon.$1, decodeAt: moon.$2),
              },
            ),
            _Disc.sun => _Drift(
              clock: _during(clock, switch (turn) {
                SkyTurn.afternoon => Motion.sunSteps,
                SkyTurn.dusk => Motion.sunSets,
                _ => Motion.sunRises,
              }),
              size: sunBox * reach,
              at: (t) => _sunAt(turn, t, place, sunBox * reach, reach),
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
        );
        final ground = Positioned.fill(
          child: RepaintBoundary(child: CustomPaint(painter: sky)),
        );
        if (turn == SkyTurn.dusk) {
          final scene = _DuskScene(
            clock: clock,
            dawn: dawn,
            pictures: pictures.scene,
            screen: screen,
            stage: place(Offset(_roofsLeft, 0) & dawn.canvas * _roofsScale),
            home: band,
            parts: parts,
            ground: skin.night.ground,
          );
          return Stack(children: [ground, ...scene.back, disc, ...scene.front]);
        }
        return Stack(
          children: [
            ground,
            disc,
            if (turn != SkyTurn.afternoon && turn != SkyTurn.dusk)
              Positioned.fill(
                child: _FarStreet(
                  clock: clock,
                  turn: turn,
                  homes: homes,
                  homesGo: homesGo,
                  place: place,
                ),
              )
            else
              // Cut to the stage inside their own picture: no clip layer.
              Positioned.fill(
                child: RepaintBoundary(
                  child: ClipRect(
                    child: Stack(
                      children: [
                        for (final name in _roofs)
                          Positioned.fromRect(
                            rect: place(
                              Offset(
                                    _roofsLeft +
                                        _layer(dawn, name).anchor.dx *
                                            _roofsScale,
                                    _layer(dawn, name).anchor.dy * _roofsScale,
                                  ) &
                                  pictures.scene[name]!.$2,
                            ),
                            child: ArtPicture(
                              pictures.scene[name]!.$1,
                              decodeAt: pictures.scene[name]!.$2,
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

  // A still transform must not invalidate the entire stage on every tick.
  // Keep the original clock coordinates for the path and its easing curve.
  static Animation<double> _during(
    Animation<double> clock,
    Interval motion, {
    double? until,
  }) => Watched(clock, (t) => t.clamp(motion.begin, until ?? motion.end));

  /// The moon at [t]: turned about its centre and moved to its place; with
  /// a [home] (the arriving screen's own moon, on the screen), from its rest
  /// on to there ([Motion.moonHome]).
  static Matrix4 _moonAt(
    SkyTurn turn,
    double t,
    Size box,
    Rect Function(Rect) place,
    Rect? home,
  ) {
    final behind = roofLine + box.height / 2 + _behind;
    final (path, u, angle) = switch (turn) {
      SkyTurn.dawn => (
        [_moonFrom, _moonVia, Offset(_moonTo, behind)],
        Motion.moonSets.transform(t.clamp(0.0, 1.0)),
        (double u) => u * _moonTurn,
      ),
      _ => (
        [
          Offset(_moonUp, leftRoofLine + _turnedHalf(box, _moonTurn) + _under),
          _moonUpVia,
          const Offset(195, sunRest),
        ],
        Motion.moonRises.transform(t.clamp(0.0, 1.0)),
        (double u) => -_moonTurn * (1 - u),
      ),
    };
    final rect = place(
      Rect.fromCenter(
        center: _bezier(path, u),
        width: box.width,
        height: box.height,
      ),
    );
    if (home != null) {
      final on = Motion.moonHome.transform(t.clamp(0.0, 1.0));
      if (on > 0) return _turned(Rect.lerp(rect, home, on)!, rect.size, 0);
    }
    return _turned(rect, rect.size, _degrees(angle(u)));
  }

  /// The sun at [t]: its box of [size] (the disc with its glow round it,
  /// [reach] times as wide) turned and moved to its place.
  static Matrix4 _sunAt(
    SkyTurn turn,
    double t,
    Rect Function(Rect) place,
    Size size,
    double reach,
  ) {
    final at = t.clamp(0.0, 1.0);
    final (path, u, angle) = switch (turn) {
      SkyTurn.afternoon => (_sunSteps, Motion.sunSteps.transform(at), 0.0),
      SkyTurn.dusk => (
        _sunSets,
        Motion.sunSets.transform(at),
        -_sunTurn * Motion.sunSets.transform(at),
      ),
      _ => (
        _sunPath,
        Motion.sunRises.transform(at),
        _sunTurn * (1 - Motion.sunRises.transform(at)),
      ),
    };
    final disc = place(
      Rect.fromCenter(
        center: _bezier(path, u),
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
      _degrees(angle),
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

  /// Half the height of a [box] turned [degrees].
  static double _turnedHalf(Size box, double degrees) {
    final turn = _degrees(degrees);
    return (box.width * math.sin(turn).abs() +
            box.height * math.cos(turn).abs()) /
        2;
  }
}

/// Which disc the stage draws at a moment: the leaving one till it has set,
/// the arriving one from its rise till the main piece covers it (with
/// nothing to cover it, to the end), and none between or after (nothing to
/// move or paint).
enum _Disc {
  moon,
  sun,
  none;

  static _Disc at(SkyTurn turn, double t, {required bool covered}) =>
      switch (turn) {
        SkyTurn.afternoon => t < Motion.voteSunCovered ? sun : none,
        SkyTurn.dusk => t < Motion.sunSets.end ? sun : none,
        SkyTurn.evening => none,
        SkyTurn.dawn =>
          t < SkyStage.moonGone
              ? moon
              : t >= Motion.sunRises.begin && t < Motion.sunCovered
              ? sun
              : none,
        SkyTurn.nightfall =>
          t >= Motion.moonRises.begin && (!covered || t < Motion.moonCovered)
              ? moon
              : none,
      };
}
