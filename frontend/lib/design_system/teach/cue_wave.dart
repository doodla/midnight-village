import 'package:flutter/widgets.dart';

import '../feel/motion_transform.dart';
import 'teach_once.dart';

/// One step of a single wave across a row of things (the `night_choose` cue
/// across the board as it opens, `vote_lock` across the vote rows): when
/// [play] is true as it is built, or turns true, [child] lifts [distance] and
/// settles, [index] steps of [stagger] after the first (first-time play
/// spec, section 2). It runs once, and again when the cue round it is replayed
/// ([CueReplay], also while it is still being taught); not at all with reduced
/// motion.
class CueWave extends StatefulWidget {
  const CueWave({
    super.key,
    required this.play,
    required this.index,
    required this.distance,
    required this.child,
  });

  final bool play;
  final int index;
  final double distance;
  final Widget child;

  /// One thing's lift and fall.
  static const each = Duration(milliseconds: 120);

  /// Between one thing's start and the next's.
  static const stagger = Duration(milliseconds: 90);

  /// The night board's lift, and the vote rows' nudge.
  static const boardLift = 8.0;
  static const rowNudge = 6.0;

  @override
  State<CueWave> createState() => _CueWaveState();
}

class _CueWaveState extends State<CueWave> with SingleTickerProviderStateMixin {
  // A returning player may never need a cue. Keep the same widget tree
  // for a replay, without a controller or tweens until it actually plays.
  AnimationController? _wave;
  Animation<double> _lift = kAlwaysDismissedAnimation;

  /// The whole wave up to and including this thing's step.
  Duration get _length => CueWave.stagger * widget.index + CueWave.each;

  @override
  void initState() {
    super.initState();
    if (widget.play) _start();
  }

  CueReplay? _replay;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final replay = CueReplay.of(context);
    if (replay == _replay) return;
    _replay?.removeListener(_start);
    _replay = replay?..addListener(_start);
  }

  @override
  void didUpdateWidget(CueWave old) {
    super.didUpdateWidget(old);
    // The same element can be another card's step after the board wraps.
    final wave = _wave;
    if (wave != null &&
        (old.index != widget.index || old.distance != widget.distance)) {
      wave.duration = _length;
      _lift = _motion(wave);
    }
    if (widget.play && !old.play) _start();
  }

  void _start() {
    final wave = _wave ??= AnimationController(vsync: this, duration: _length);
    _lift = _motion(wave);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !MediaQuery.disableAnimationsOf(context)) {
        wave.forward(from: 0);
      }
    });
  }

  @override
  void dispose() {
    _replay?.removeListener(_start);
    _wave?.dispose();
    super.dispose();
  }

  Animation<double> _motion(AnimationController wave) {
    final total = wave.duration!.inMicroseconds;
    final start = (CueWave.stagger * widget.index).inMicroseconds / total;
    // Up and back down within this thing's own step of the wave.
    return TweenSequence([
      if (start > 0)
        TweenSequenceItem(tween: ConstantTween(0.0), weight: start),
      TweenSequenceItem(
        tween: Tween(begin: 0.0, end: -widget.distance),
        weight: (1 - start) / 2,
      ),
      TweenSequenceItem(
        tween: Tween(begin: -widget.distance, end: 0.0),
        weight: (1 - start) / 2,
      ),
    ]).animate(wave);
  }

  static Matrix4 _move(double lift) => Matrix4.translationValues(0, lift, 0);

  @override
  Widget build(BuildContext context) {
    // Two layers: the moving one (only its transform is redone each frame)
    // and the thing's own, painted once.
    return RepaintBoundary(
      child: MotionTransform(
        animation: _lift,
        matrix: _move,
        // The thing lifts as one picture: the paper in it is painted once, not
        // again every frame the wave moves it.
        child: RepaintBoundary(child: widget.child),
      ),
    );
  }
}
