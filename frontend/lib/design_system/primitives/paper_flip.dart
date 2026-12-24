import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../feel/press.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/skin.dart';

/// A card turning over like a piece of cut paper: the one turn-over the
/// design system has (`docs/design/feel.md`, "The micro-interactions"). [back] is what
/// lies face down and sets the size; [face] is what shows when [turned].
///
/// - The paper is lifted by a thumb: it rises a little ([lift], [grow]) and
///   its shadow falls further away ([drop]) as it goes through the edge, and
///   it comes down on the other side with a small settle ([settle]: it
///   swings a few degrees past flat and back, inside the same turn).
/// - The face is turned the right way round (never mirrored) and is built
///   offstage from the moment it is [turned], and shown only once past the
///   edge. Offstage it is not painted and not in the semantics tree, so a
///   hidden secret is not visible to anyone.
/// - It never makes anything wait. Turning to the face takes [turn], back
///   [turnBack]; a turn let go of half way goes back from where it is, in
///   proportion to what is left of it; taken again, goes on from there.
///   Under reduce motion it is a cut to the end state.
/// - [press], a finger's own press (`Pressable`), shrinks the back a little
///   ([dip]) from the frame the finger lands, by paint alone, and gives it
///   back over the first half of the turn, so it is gone by the edge, where
///   the face (drawn unpressed) takes over: no jump in size or place, held
///   or let go. What the back draws of the press itself (04's hero sinking
///   toward its shadow) reads it through [PressScope], eased the same way.
///   No dip under reduce motion.
/// - [onLanded] is told each time the face lands (the end of the turn to it,
///   a cut included): the card's one vibration goes here.
///
/// It lays out once: a turn only changes the matrix its two sides are drawn
/// with, each kept in its own repaint boundary, so a frame of the turn is
/// two transforms and no layout.
class PaperFlip extends StatefulWidget {
  const PaperFlip({
    super.key,
    required this.turned,
    required this.back,
    required this.face,
    this.press,
    this.onFaceUp,
    this.onLanded,
    this.reach = 0,
  });

  final bool turned;
  final Animation<double>? press;
  final Widget back;

  /// How much further down than the back the face comes (it is painted there,
  /// over what lies under the card; the layout stays the back's).
  final double reach;

  /// The face, at the back's width and height, and [reach] more. Called from
  /// the moment the card is [turned] (built offstage), and again each time the
  /// card is rebuilt.
  final WidgetBuilder face;

  /// Told in each frame of the turn to the face, and at rest there, that is
  /// drawn with the face up. Called while building: it may only take note.
  final VoidCallback? onFaceUp;

  final VoidCallback? onLanded;

  /// How far the paper rises at the edge, and how much larger it is there.
  static const lift = Space.sm;
  static const grow = 0.03;

  /// How much further its shadow falls at the edge, beyond the lift.
  static const drop = Space.xs;

  /// How dark the shadow block is while the card is off the table on a
  /// dressed screen (a plain one's is solid).
  static const shadowAlpha = 0.55;

  /// How far a finger presses the back down (a share of its size).
  static const dip = 0.02;

  /// How far past flat the paper swings as it lands, a share of the turn.
  static const settle = 0.03;

  /// Perspective: the near side of the turning card is larger.
  static const perspective = 0.001;

  /// To the face, and back to the cover (the same as the fade it replaces:
  /// letting go hides it as fast as before).
  static const turn = Motion.quick;
  static const turnBack = Motion.press;

  /// A thumb sets the paper going quickly and it eases down onto the table,
  /// settling a few degrees past flat.
  static const landing = Cubic(0.3, 0.55, 0.35, 1 + 4 * settle);

  /// Whether the card is face up at [value] of the turn (0 face down, 1 up).
  static bool isFaceUp(double value) => value >= 0.5;

  @override
  State<PaperFlip> createState() => _PaperFlipState();
}

class _PaperFlipState extends State<PaperFlip> with TickerProviderStateMixin {
  /// How far the card has turned: 0 face down, 1 face up; a little over 1
  /// while it settles.
  late final AnimationController _turn = AnimationController.unbounded(
    vsync: this,
    value: widget.turned ? 1 : 0,
  );

  /// The finger's press as the back draws it: given back over the first
  /// half of the turn.
  late _TurnedPress? _press = _pressFor(widget.press);

  _TurnedPress? _pressFor(Animation<double>? press) =>
      press == null ? null : _TurnedPress(press, _turn);

  Widget? _face;
  var _still = false;

  @override
  void initState() {
    super.initState();
    _turn.addStatusListener(_landed);
    _turn.addListener(_dropFace);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(PaperFlip old) {
    super.didUpdateWidget(old);
    if (widget.turned != old.turned) _go(widget.turned);
    if (widget.press != old.press) _press = _pressFor(widget.press);
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  void _go(bool turned) {
    final at = _turn.value;
    if (_still) {
      _turn.value = turned ? 1 : 0;
      if (turned) widget.onLanded?.call();
      return;
    }
    if (turned) {
      if (at >= 1) {
        _turn.stop();
        return;
      }
      _turn.animateTo(
        1,
        duration: PaperFlip.turn * (1 - math.max(0.0, at)),
        curve: PaperFlip.landing,
      );
    } else {
      if (at <= 0) {
        _turn.stop();
        return;
      }
      _turn.animateTo(
        0,
        duration: PaperFlip.turnBack * math.min(1.0, at),
        curve: Motion.curve,
      );
    }
  }

  void _landed(AnimationStatus status) {
    if (status == AnimationStatus.completed && widget.turned) {
      widget.onLanded?.call();
    }
  }

  /// Once the card is back past the edge nothing of the face is kept.
  void _dropFace() {
    if (_face != null && !widget.turned && !PaperFlip.isFaceUp(_turn.value)) {
      setState(() => _face = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    // The face is made when it is wanted, never before, and stays the same
    // widget through the turn so a frame of it re-lays-out nothing.
    _face = widget.turned || PaperFlip.isFaceUp(_turn.value)
        ? RepaintBoundary(child: widget.face(context))
        : null;
    final press = _press;
    // A finger's own press dips the back by paint alone (nothing rebuilt).
    final Widget back = press == null
        ? RepaintBoundary(child: widget.back)
        : PressSink(
            press: press,
            shrink: PaperFlip.dip,
            child: RepaintBoundary(
              child: PressScope(press: press, child: widget.back),
            ),
          );
    final face = _face;
    final skin = context.skin;
    final elevation = context.ground.elevation.heroSlab;
    final shadow = elevation.layers.isEmpty ? null : elevation.layers.last;
    final radius = BorderRadius.circular(skin.shape.radius);
    return LayoutBuilder(
      builder: (context, _) => AnimatedBuilder(
        animation: _turn,
        builder: (context, _) {
          final value = _turn.value;
          final angle = value * math.pi;
          final up = PaperFlip.isFaceUp(value);
          if (up && widget.turned) widget.onFaceUp?.call();
          // 0 flat, 1 edge on: the lift, the growth and the fall of the
          // shadow all follow it.
          final edgeOn = math.sin(angle.clamp(0.0, math.pi));
          final scale = 1 + PaperFlip.grow * edgeOn;
          Matrix4 matrix(double dy, double scale, double turn) =>
              Matrix4.translationValues(0, dy, 0)
                ..setEntry(3, 2, PaperFlip.perspective)
                ..scaleByDouble(scale, scale, scale, 1)
                ..rotateY(turn);
          final lifted = -PaperFlip.lift * edgeOn;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              // Its shadow on the table: it stays down while the card rises,
              // so the two part.
              Positioned.fill(
                bottom: up ? -widget.reach : 0,
                child: shadow == null || edgeOn == 0
                    ? const SizedBox.shrink()
                    : Transform(
                        alignment: Alignment.center,
                        transform: matrix(
                          shadow.offset.dy + PaperFlip.drop * edgeOn,
                          1,
                          angle,
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: context.dress.isPaper
                                ? shadow.color.withValues(
                                    alpha: PaperFlip.shadowAlpha,
                                  )
                                : shadow.color,
                            borderRadius: radius,
                          ),
                        ),
                      ),
              ),
              // The back sets the size, seen or not (kept laid out, not drawn).
              Visibility(
                visible: !up,
                maintainState: true,
                maintainAnimation: true,
                maintainSize: true,
                child: Transform(
                  alignment: Alignment.center,
                  transform: matrix(lifted, scale, angle),
                  child: back,
                ),
              ),
              Positioned.fill(
                bottom: -widget.reach,
                child: face == null
                    ? const SizedBox.shrink()
                    : Offstage(
                        offstage: !up,
                        child: Transform(
                          alignment: Alignment.center,
                          transform: matrix(lifted, scale, angle - math.pi),
                          child: face,
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A finger's [press] on the back, given back over the first half of the
/// [turn] (`press * (1 - 2 * turn)`, nothing past the edge). It tells its
/// listeners only when its value changes: held face up it is still, so the
/// back's paper is not painted again on every frame of the turn.
class _TurnedPress extends Animation<double>
    with
        AnimationLazyListenerMixin,
        AnimationLocalListenersMixin,
        AnimationLocalStatusListenersMixin {
  _TurnedPress(this.press, this.turn);

  final Animation<double> press;
  final Animation<double> turn;
  double? _told;

  @override
  double get value => press.value * (1 - (turn.value * 2).clamp(0.0, 1.0));

  @override
  AnimationStatus get status => press.status;

  void _moved() {
    final now = value;
    if (now == _told) return;
    _told = now;
    notifyListeners();
  }

  @override
  void didStartListening() {
    _told = value;
    press
      ..addListener(_moved)
      ..addStatusListener(notifyStatusListeners);
    turn.addListener(_moved);
  }

  @override
  void didStopListening() {
    press
      ..removeListener(_moved)
      ..removeStatusListener(notifyStatusListeners);
    turn.removeListener(_moved);
  }
}
