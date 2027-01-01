import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

import '../feel/motion_transform.dart';
import '../feel/phase_change.dart';
import '../layout/space.dart';

/// A card asking to be looked at: its lower edge comes a little off the
/// table, as a thumb lifts a card to peek at it, and lies down again. Once as
/// the screen comes to rest, once more if it still [asks] after [again], and
/// no more; and at every tap that opens nothing ([lifts]), so a tap shows what
/// a hold will do. What is under it is never drawn, only its shadow. Every phone's
/// card does the same, whatever the role. Reduce motion: it lies still.
class LiftedEdge extends StatefulWidget {
  const LiftedEdge({
    super.key,
    this.asks = false,
    this.lifts = 0,
    required this.child,
  });

  final bool asks;

  /// Counts the taps it answers: one more, and it lifts.
  final int lifts;
  final Widget child;

  static const first = Duration(milliseconds: 400);
  static const again = Duration(seconds: 9);
  static const up = Duration(milliseconds: 380);
  static const stands = Duration(milliseconds: 260);
  static const down = Duration(milliseconds: 320);
  static final lift = up + stands + down;

  /// How far the edge swings up round the card's top.
  static const swing = 38 * math.pi / 180;

  @override
  State<LiftedEdge> createState() => _LiftedEdgeState();
}

class _LiftedEdgeState extends State<LiftedEdge>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: LiftedEdge.lift,
  );
  Animation<double>? _change;
  Timer? _next;
  var _begun = false;

  static final _height = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: Motion.curve)),
      weight: LiftedEdge.up.inMilliseconds.toDouble(),
    ),
    TweenSequenceItem(
      tween: ConstantTween(1),
      weight: LiftedEdge.stands.inMilliseconds.toDouble(),
    ),
    TweenSequenceItem(
      tween: Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: Motion.fall)),
      weight: LiftedEdge.down.inMilliseconds.toDouble(),
    ),
  ]);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_begun) return;
    final scope = ChangeScope.maybeOf(context);
    _change?.removeStatusListener(_changed);
    _change = scope?.change == null ? null : scope!.clock;
    _change?.addStatusListener(_changed);
    if (_change?.isCompleted ?? true) _begin();
  }

  void _changed(AnimationStatus status) {
    if (status.isCompleted) _begin();
  }

  void _begin() {
    if (_begun) return;
    _begun = true;
    _ask();
  }

  void _ask() {
    _next?.cancel();
    _next = Timer(LiftedEdge.first, () {
      if (!widget.asks) return;
      _play();
      _next = Timer(LiftedEdge.again, () {
        if (widget.asks) _play();
      });
    });
  }

  void _play() {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    _clock.forward(from: 0);
  }

  @override
  void didUpdateWidget(LiftedEdge old) {
    super.didUpdateWidget(old);
    if (old.asks && !widget.asks) _clock.value = 1;
    if (!old.asks && widget.asks && _begun) _ask();
    if (old.lifts != widget.lifts) _play();
  }

  @override
  void dispose() {
    _next?.cancel();
    _change?.removeStatusListener(_changed);
    _clock.dispose();
    super.dispose();
  }

  late final _rise = _clock.drive(_height);

  static Matrix4 _tilt(double height) => Matrix4.identity()
    ..setEntry(3, 2, 0.0018)
    ..rotateX(-LiftedEdge.swing * height);

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Shadow(_rise),
    child: MotionTransform(
      animation: _rise,
      alignment: Alignment.topCenter,
      matrix: _tilt,
      child: widget.child,
    ),
  );
}

/// The lifted edge's shadow on the table: wider, softer and paler the higher
/// it is, and with no edge of its own.
class _Shadow extends CustomPainter {
  _Shadow(this.height) : super(repaint: height);

  final Animation<double> height;

  @override
  void paint(Canvas canvas, Size size) {
    final up = height.value;
    if (up <= 0) return;
    final spread = lerpDouble(0, Space.sm, up)!;
    canvas.drawRect(
      Rect.fromLTRB(
        Space.xs - spread / 2,
        size.height * 0.5,
        size.width - Space.xs + spread / 2,
        size.height - Space.lg,
      ),
      Paint()
        ..color = Color.fromRGBO(10, 12, 30, lerpDouble(0.5, 0.3, up)!)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2 + 6 * up),
    );
  }

  @override
  bool shouldRepaint(_Shadow old) => old.height != height;
}
