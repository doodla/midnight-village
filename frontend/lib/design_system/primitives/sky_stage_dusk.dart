part of 'sky_stage.dart';

/// Where the screen a dusk lands on draws its band (the end board's sky,
/// the dawn gallows covering it): a box across the top of the screen,
/// centred, [band] big. Told by that screen as it lays out, read by the
/// stage as it paints. Null: told by none, and the scene stays where it is.
class SkyHome {
  Size? band;
}

/// The [SkyHome] of the screens under it and of their stage.
class SkyHomeScope extends InheritedWidget {
  const SkyHomeScope({super.key, required this.home, required super.child});

  final SkyHome home;

  static SkyHome? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SkyHomeScope>()?.home;

  @override
  bool updateShouldNotify(SkyHomeScope old) => home != old.home;
}

/// Every picture of the stage and the box it is decoded at: the moon, the
/// sun and the dawn gallows' layers by name, at the stage's scale.
class _Pictures {
  const _Pictures(this.moon, this.sun, this.scene);

  factory _Pictures.of(Skin skin) {
    final art = skin.art;
    final dawn = art.layeredScene(LayeredSceneId.dawnGallows);
    final night = art.layeredScene(LayeredSceneId.nightVillage);
    final moon = SkyStage._layer(night, SkyStage.moonLayer);
    return _Pictures(
      (
        art.layer(LayeredSceneId.nightVillage, moon),
        SkyStage._moonBox(night, moon),
      ),
      (art.dawn(DawnPiece.sun), const Size.square(SkyStage._sunWidth)),
      {
        for (final name in SkyStage._scene)
          name: (
            art.layer(LayeredSceneId.dawnGallows, SkyStage._layer(dawn, name)),
            SkyStage._layer(dawn, name).size * SkyStage._roofsScale,
          ),
      },
    );
  }

  final (ArtImage, Size) moon;
  final (ArtImage, Size) sun;
  final Map<String, (ArtImage, Size)> scene;
}

/// The dusk's scene: the dawn gallows' layers laid on the stage as its
/// roofs are ([stage], the canvas's box there), each drawn once and moved;
/// the gallows are not in it (the band's skyline fades them in, at their
/// size and place, once it takes over), the birds come, and the skin's dusk
/// deepens over the sky's picture. From [Motion.duskHome]
/// all of it goes, as one, to the canvas's box in the end board's band
/// ([home]): the dusk there as tall as that band draws it.
class _DuskScene {
  _DuskScene({
    required this.clock,
    required this.dawn,
    required this.pictures,
    required this.screen,
    required this.stage,
    required this.home,
    required this.parts,
    required this.ground,
  });

  final Animation<double> clock;
  final LayeredScene dawn;
  final Map<String, (ArtImage, Size)> pictures;
  final Size screen;
  final Rect stage;
  final SkyHome? home;
  final PaperParts parts;

  /// The end board's own ground, already under the village as it leaves.
  final Color ground;

  // The roofs, hills, sky and birds travel together only during duskHome.
  late final _travel = SkyStage._during(clock, Motion.duskHome);

  List<Widget> get back => [
    _layer('sky_plate'),
    Positioned.fill(
      child: RepaintBoundary(child: CustomPaint(painter: _DuskTint(this))),
    ),
  ];

  List<Widget> get front => [
    _layer('hills_far'),
    _layer('birds', opacity: Watched(clock, Motion.birdsCome.transform)),
    _layer('roofs_mid'),
    _layer('roofs_near'),
  ];

  /// The band's box on the screen, and the canvas's geometry in it; null
  /// while no screen has told it.
  (Rect, SceneGeometry)? get _band {
    final band = home?.band;
    if (band == null) return null;
    return (
      Offset((screen.width - band.width) / 2, 0) & band,
      SceneGeometry.cover(dawn, band),
    );
  }

  /// How far the scene has gone to the band at [t].
  double _homeAt(double t) =>
      home?.band == null ? 0 : Motion.duskHome.transform(t.clamp(0.0, 1.0));

  /// The canvas's box on the screen once it has gone [home] of the way to
  /// the band.
  Rect canvasAt(double home) {
    if (home == 0) return stage;
    final band = _band;
    if (band == null) return stage;
    final (box, geometry) = band;
    final there = box.topLeft + geometry.origin & dawn.canvas * geometry.scale;
    return Rect.lerp(stage, there, home)!;
  }

  Widget _layer(String name, {Animation<double>? opacity}) {
    final layer = SkyStage._layer(dawn, name);
    final (image, decodeAt) = pictures[name]!;
    final box = layer.size * (stage.width / dawn.canvas.width);
    return _Drift(
      clock: _travel,
      size: box,
      at: (t) {
        final canvas = canvasAt(_homeAt(t));
        final k = canvas.width / dawn.canvas.width;
        return SkyStage._turned(
          canvas.topLeft + layer.anchor * k & layer.size * k,
          box,
          0,
        );
      },
      child: ArtPicture(image, decodeAt: decodeAt, opacity: opacity),
    );
  }
}

/// The skin's dusk over the dusk's sky, as deep as [Motion.duskComes] has
/// brought it: from the top of the screen down to the roofs, and once the
/// scene goes to the band, to where the band's own dusk ends (the skin's
/// reach, or the band where it is shorter). From the top, so the stage's
/// sky above the sky's picture reddens with it and no edge shows. It lays
/// the end board's ground under the village too, so no day sky shows there.
class _DuskTint extends CustomPainter {
  _DuskTint(_DuskScene scene)
    : this._(
        scene,
        Watched(
          scene.clock,
          (t) =>
              (Motion.duskComes.transform(t.clamp(0.0, 1.0)), scene._homeAt(t)),
        ),
      );

  _DuskTint._(this.scene, this.turn) : super(repaint: turn);

  final _DuskScene scene;

  /// How deep the dusk is and how far the scene has gone to the band.
  final Animation<(double, double)> turn;

  @override
  void paint(Canvas canvas, Size size) {
    final (deep, home) = turn.value;
    final parts = scene.parts;
    final at = scene.canvasAt(home);
    // Under the roofs' foot, which the village uncovers as it goes.
    final foot = at.bottom - _underRoofs;
    if (foot < size.height) {
      canvas.drawRect(
        Rect.fromLTRB(0, foot, size.width, size.height),
        Paint()..color = scene.ground,
      );
    }
    if (deep <= 0) return;
    final k = at.width / scene.dawn.canvas.width;
    final band = scene._band;
    final double bottom;
    var sides = Offset.zero & size;
    if (band == null) {
      bottom = SkyStage.roofLine / SkyStage._roofsScale;
    } else {
      final (box, geometry) = band;
      bottom =
          (math.min(parts.duskReach, box.height) - geometry.origin.dy) /
          geometry.scale;
      sides = Rect.lerp(sides, box, home)!;
    }
    final rect = Rect.fromLTRB(
      sides.left,
      sides.top,
      sides.right,
      at.top + bottom * k,
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            for (final color in parts.duskTint)
              color.withValues(alpha: color.a * deep),
          ],
          stops: parts.duskStops,
        ).createShader(rect),
    );
  }

  static const _underRoofs = 2.0;

  @override
  bool shouldRepaint(_DuskTint old) =>
      turn.value != old.turn.value ||
      scene.parts != old.scene.parts ||
      scene.ground != old.scene.ground ||
      scene.stage != old.scene.stage ||
      scene.dawn != old.scene.dawn ||
      scene._band?.$1 != old.scene._band?.$1;
}
