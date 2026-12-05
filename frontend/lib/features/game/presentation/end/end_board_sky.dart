part of 'end_board_view.dart';

/// The end board's sky and ground: the square at dawn ([EndDawnSky]) across
/// the top, [band] tall and [width] wide, told to the dusk that lands on it
/// (`SkyHome`), and the night's ground under it. In the dusk the ground comes
/// in with the change's ink, and the band shows from its first ink: until then
/// the dusk's own stage draws the same village in the same place.
class EndSky extends StatelessWidget {
  const EndSky({super.key, required this.width, required this.band});

  final double width;
  final double band;

  @override
  Widget build(BuildContext context) {
    SkyHomeScope.maybeOf(context)?.band = Size(width, band);
    final ink = ChangeScope.maybeOf(context)?.ground;
    final sky = Stack(
      children: [
        const Positioned.fill(child: RepaintBoundary(child: EndDawnSky())),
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
                  animation: ink,
                  builder: (context, sky) =>
                      Opacity(opacity: ink.value > 0 ? 1 : 0, child: sky),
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
  const EndDawnSky({super.key});

  @override
  Widget build(BuildContext context) => LayeredArt(
    LayeredSceneId.dawnGallows,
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
