part of 'scene_switcher.dart';

/// The darkening of the leaving screen under the night coming down (the
/// dusk), moving with it.
class _Dim extends StatelessWidget {
  const _Dim({super.key, required this.slide, required this.dim});

  final Animation<Offset> slide;
  final Animation<double> dim;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: SlideTransition(
        position: slide,
        child: FadeTransition(
          opacity: dim,
          child: ColoredBox(color: context.skin.night.shadow),
        ),
      ),
    ),
  );
}

/// The paper edge of the sheet that moves, and the hard shadow it casts, which
/// grows with the sheet's height above what it is over: the dawn's night
/// sheet, its top edge sinking, shadows the day; the dusk's, its foot coming
/// down, shadows the table.
class _Edge extends StatelessWidget {
  const _Edge({super.key, required this.kind, required this.slide});

  final SceneKind kind;
  final Animation<Offset> slide;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final night = skin.night;
    final lip = skin.shape.paperLip;
    final widest = skin.shape.paperShadow;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, box) => AnimatedBuilder(
            animation: slide,
            builder: (context, _) {
              final dy = slide.value.dy;
              final children = switch (kind) {
                // Above the top edge of the sinking night: its shadow thins
                // as the night goes.
                SceneKind.dawn => () {
                  final top = box.maxHeight * dy;
                  final shadow = widest * (1 - 0.75 * dy);
                  return [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: top - shadow,
                      height: shadow,
                      child: ColoredBox(color: night.shadow),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: top,
                      height: lip,
                      child: ColoredBox(color: night.paperEdge),
                    ),
                  ];
                }(),
                // Below the foot of the sheet coming down: the shadow
                // shortens as it lands.
                SceneKind.dusk => () {
                  final foot = box.maxHeight * (1 + dy);
                  final shadow = widest * (0.25 - 0.75 * dy);
                  return [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: foot,
                      height: lip,
                      child: ColoredBox(color: night.paperEdge),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: foot + lip,
                      height: shadow,
                      child: ColoredBox(color: night.shadow),
                    ),
                  ];
                }(),
              };
              return Stack(children: children);
            },
          ),
        ),
      ),
    );
  }
}
