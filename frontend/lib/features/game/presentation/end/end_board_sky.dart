part of 'end_board_view.dart';

/// The end board's sky and ground: the square at dawn ([EndDawnSky]) across
/// the top, [band] tall and [width] wide, told to the dusk that lands on it
/// (`SkyHome`), and the night's ground under it. In the dusk the ground comes
/// in with the change's ink. The band shows once the dusk's own stage has
/// brought its village home ([Motion.duskHome]): until then that stage draws
/// the village, and from then the band draws it in the same place and size,
/// the gallows, which only the band has, fading in on the skyline. As the
/// table comes back ([TableChanges.playAgain]) it goes with the ground.
class EndSky extends StatelessWidget {
  const EndSky({super.key, required this.width, required this.band});

  final double width;
  final double band;

  @override
  Widget build(BuildContext context) {
    SkyHomeScope.maybeOf(context)?.band = Size(width, band);
    final scope = ChangeScope.maybeOf(context);
    final ink = scope?.ground;
    final dusk = scope?.change?.name == TableChanges.voteEnds.name;
    final home = scope?.change?.name == TableChanges.playAgain.name;
    final sky = Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: EndDawnSky(
              gallows: dusk
                  ? scope!.clock.drive(CurveTween(curve: Motion.gallowsStand))
                  : null,
            ),
          ),
        ),
        const Positioned.fill(child: NightSky()),
      ],
    );
    return Stack(
      children: [
        if (ink != null)
          Positioned.fill(
            top: band,
            child: CustomPaint(
              painter: GroundPaint(context.skin.night.ground, ink),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: band,
          child: ink == null
              ? sky
              : AnimatedBuilder(
                  animation: dusk ? scope!.clock : ink,
                  builder: (context, sky) => Opacity(
                    opacity: home
                        ? ink.value.clamp(0.0, 1.0)
                        : (dusk
                              ? scope!.clock.value >= Motion.duskHome.end
                              : ink.value > 0)
                        ? 1
                        : 0,
                    child: sky,
                  ),
                  child: sky,
                ),
        ),
      ],
    );
  }
}

/// The square at dawn above the board: the sky plate under a dusk (the
/// skin's), then the gallows and the roofs, so the banner is the bright thing.
class EndDawnSky extends StatelessWidget {
  const EndDawnSky({super.key, this.gallows});

  /// How opaque the gallows are; null: all the way.
  final Animation<double>? gallows;

  @override
  Widget build(BuildContext context) => LayeredArt(
    LayeredSceneId.dawnGallows,
    fades: {'gallows': ?gallows},
    slots: {
      'sun': (context, geometry, slot) {
        final parts = context.skin.parts;
        final dusk = IgnorePointer(
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: parts.duskReach,
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: parts.duskTint,
                    stops: parts.duskStops,
                  ),
                ),
              ),
            ),
          ),
        );
        // At night the moon is up behind the hills and the roofs.
        return Stack(
          children: [
            Positioned.fill(child: dusk),
            const Positioned.fill(child: NightMoon()),
          ],
        );
      },
    },
  );
}

/// The banner: the result by day ([day]); while the night plays, the step's
/// line, read out as each step comes and a screen reader's way on. Bone at
/// night: red is the result's (the Werewolf team won).
class _NightBanner extends StatelessWidget {
  const _NightBanner({required this.day});

  final Widget day;

  @override
  Widget build(BuildContext context) {
    final night = EndNightScope.maybeOf(context);
    if (night == null || !night.on) return day;
    return Semantics(
      liveRegion: true,
      button: true,
      label: night.line,
      onTap: night.next,
      excludeSemantics: true,
      child: BannerSlice.sentences(forms: [night.line]),
    );
  }
}

/// The banner in its place, the screen's title ([ScreenHead]): its [height]
/// is its words'; in the reveal furled on the roof until its beat.
class _HungBanner extends StatelessWidget {
  const _HungBanner({
    required this.banner,
    required this.width,
    required this.height,
    required this.restDrop,
  });

  final EndBanner banner;
  final double width;
  final double height;
  final double restDrop;

  @override
  Widget build(BuildContext context) {
    final driver = EndRevealScope.maybeOf(context);
    final words = EndRead.banner.part(
      _NightBanner(
        day: BannerSlice.sentences(
          forms: banner.forms,
          minLines: 2,
          red: banner.red,
        ),
      ),
    );
    return LanternEdge(
      child: ScreenHead(
        child: driver == null
            ? words
            : revealUnroll(
                driver,
                words,
                width: width,
                height: height,
                restDrop: restDrop,
              ),
      ),
    );
  }
}
