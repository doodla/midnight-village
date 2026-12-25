import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../../../design_system/primitives/art_picture.dart';
import '../../../../design_system/primitives/paper_scrap.dart';
import '../../../../design_system/skin/card_back_scope.dart';
import '../../../../design_system/skin/skin.dart';
import 'end_night.dart';
import 'end_reveal.dart';

/// A trial: two card backs rise from behind "What happened", cross and sink,
/// once per run of the app, on a settled board whose night moved a card.
class TryHint extends StatefulWidget {
  const TryHint({super.key, required this.twoLines, required this.child});

  /// Built with `--dart-define=TRY_HINT=true`.
  @visibleForTesting
  static bool on = const bool.fromEnvironment('TRY_HINT');

  /// Shown, or What happened already opened, in this run of the app.
  static bool spent = false;

  static const cardKey = ValueKey('try-hint-card');

  final bool twoLines;
  final Widget child;

  @override
  State<TryHint> createState() => _TryHintState();
}

class _TryHintState extends State<TryHint> with SingleTickerProviderStateMixin {
  static const _still = Duration(milliseconds: 500);
  static const _length = 1150;

  late final _clock =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: _length),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _end();
      });
  Timer? _wait;
  var _playing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    final may =
        TryHint.on &&
        !TryHint.spent &&
        (EndNightScope.maybeOf(
              context,
            )?.story?.steps.any((s) => s.kind.moves) ??
            false) &&
        EndRevealScope.maybeOf(context) == null &&
        !media.disableAnimations &&
        !media.accessibleNavigation;
    if (!may) {
      _wait?.cancel();
      _wait = null;
      if (_playing) _end();
    } else if (!_playing) {
      _wait ??= Timer(_still, _play);
    }
  }

  void _play() {
    if (!mounted || TryHint.spent) return;
    TryHint.spent = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_touched);
    setState(() => _playing = true);
    unawaited(_clock.forward(from: 0));
  }

  void _touched(PointerEvent event) {
    if (event is PointerDownEvent) _end();
  }

  void _end() {
    if (!_playing || !mounted) return;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_touched);
    _clock.stop();
    setState(() => _playing = false);
  }

  @override
  void dispose() {
    _wait?.cancel();
    if (_playing) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_touched);
    }
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!TryHint.on) return widget.child;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        if (_playing)
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: LayoutBuilder(
                  builder: (context, box) => AnimatedBuilder(
                    animation: _clock,
                    builder: (context, _) => _cards(context, box.biggest),
                  ),
                ),
              ),
            ),
          ),
        KeyedSubtree(key: const ValueKey('scrap'), child: widget.child),
      ],
    );
  }

  static const _card = Size(26, 32);
  static const _rise = 18.0;

  /// The second is drawn over the first, which hops as they pass.
  Widget _cards(BuildContext context, Size scrap) {
    final t = _clock.value * _length;
    double ease(double x) => (1 - math.cos(math.pi * x.clamp(0, 1))) / 2;
    final up = math.min(ease(t / 230), 1 - ease((t - 900) / 250));
    final u = ease((t - 280) / 560);
    final paperTop = widget.twoLines || scrap.height > PaperScrap.touchHeight
        ? 0.0
        : (scrap.height - PaperScrap.paperHeight) / 2;
    Widget card(double side, double hop) => Positioned(
      left: scrap.width / 2 + side * 18.7 * (1 - 2 * u) - _card.width / 2,
      top: paperTop + 4 - _rise * up - hop,
      child: Transform.rotate(
        angle: side * (1 - 2 * u) * 7 * math.pi / 180,
        child: const _Back(key: TryHint.cardKey, size: _card),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [card(-1, 3 * math.sin(math.pi * u)), card(1, 0)],
    );
  }
}

class _Back extends StatelessWidget {
  const _Back({super.key, required this.size});

  final Size size;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(context.skin.shape.radiusTiny);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.skin.paper.paper,
        borderRadius: radius,
        boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 4)],
      ),
      child: SizedBox.fromSize(
        size: size,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: ClipRRect(
            borderRadius: radius,
            child: ArtPicture(context.cardBack),
          ),
        ),
      ),
    );
  }
}
