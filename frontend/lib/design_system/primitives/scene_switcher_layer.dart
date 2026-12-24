part of 'scene_switcher.dart';

/// One screen in the switcher: its own [key], which keeps its state from
/// arriving to leaving in whatever layer it is then in, and the standing
/// pieces it holds.
class _Scene {
  _Scene(this.pieces);

  final key = GlobalKey();

  /// Null: the switcher carries none.
  StayKeys? pieces;

  RenderPartedScreen? get drawn =>
      RenderPartedScreen.under(key.currentContext?.findRenderObject());
}

/// The screen made ahead.
class _Ahead<T> {
  _Ahead(SceneAhead<T> ahead, this.scene)
    : stage = ahead.stage,
      child = ahead.child;

  final T stage;
  final _Scene scene;
  Widget child;
}

/// One screen in the switcher: always the same shape of widgets, so a screen
/// keeps its state from arriving to leaving. The [live] one is the screen
/// shown: never behind anything that stops a touch, its semantics in from
/// the first frame; a touch on it while it moves settles the change
/// ([onTouch]) and presses what it lands on. The other is for the eyes only.
class _Layer extends StatelessWidget {
  const _Layer({
    super.key,
    required this.pieces,
    this.hollow = false,
    this.presence = Presence.shown,
    this.steps,
    required this.live,
    required this.leaving,
    required this.change,
    required this.clock,
    required this.pair,
    required this.ink,
    required this.onTouch,
    required this.child,
  });

  final StayKeys? pieces;

  /// Its standing pieces are another screen's for now.
  final bool hollow;
  final Presence presence;
  final QuietSteps? steps;
  final bool live;
  final bool leaving;
  final PhaseChange? change;
  final Animation<double> clock;
  final PartPair? pair;
  final Animation<double> ink;
  final VoidCallback? onTouch;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ahead = presence == Presence.ahead;
    return IgnorePointer(
      ignoring: !live,
      child: BackMute(
        muted: !live,
        child: ExcludeSemantics(
          excluding: !live,
          child: ExcludeFocus(
            excluding: ahead,
            child: TickerMode(
              enabled: !ahead,
              child: Listener(
                onPointerDown: onTouch == null ? null : (_) => onTouch!(),
                child: FadeTransition(
                  opacity: ink,
                  alwaysIncludeSemantics: true,
                  child: Unseen(
                    unseen: ahead,
                    child: AheadScope(
                      presence: presence,
                      steps: steps,
                      child: StayScope(
                        keys: pieces,
                        hollow: hollow,
                        child: PartedScreen(
                          change: change,
                          clock: clock,
                          leaving: leaving,
                          pair: pair,
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
