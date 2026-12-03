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

/// The paper edge of the night sheet coming down (the dusk), and the hard
/// shadow it casts on the table below its foot, shortening as it lands.
class _Edge extends StatelessWidget {
  const _Edge({super.key, required this.slide});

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
              final foot = box.maxHeight * (1 + slide.value.dy);
              final shadow = widest * (0.25 - 0.75 * slide.value.dy);
              return Stack(
                children: [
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
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
