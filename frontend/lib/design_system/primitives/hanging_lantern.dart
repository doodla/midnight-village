import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../feel/ambient.dart';
import '../layout/space.dart';
import '../skin/skin.dart';
import 'paper_lantern.dart';

/// The one sign that something is on its way, or lost: a paper lantern
/// hanging on its cord, let down when [down] turns true and drawn back up
/// when it turns false.
///
/// Its cord always starts at a real edge: it runs up from where the lantern
/// is laid to the nearest [LanternEdge] above it (a band's foot, the top of
/// the cobbles), else to the top of the screen, and the lantern comes down
/// from behind that edge. Its own box is only the [cord] below where it is
/// laid and the lantern itself, so it never takes more room than that.
///
/// [lit]: it burns and swings gently about the top of its cord, as far each
/// way at the lantern whatever the cord's length, for as long as it is lit
/// and down. Out: the light is gone at once, the swing settles to still,
/// and one curl of smoke rises once; then nothing moves. Lit again, it
/// swings again.
///
/// Its cost on a frame while it swings: one turn of a picture drawn once
/// (the lantern, in its own layer), in paint only: nothing is built or laid
/// out again, drawn again, blurred or cut. With reduce motion it hangs
/// still, lit or out, and no smoke rises.
class HangingLantern extends StatefulWidget {
  const HangingLantern({
    super.key,
    required this.lit,
    this.down = true,
    this.onUp,
    this.cord = Sizes.hangCord,
  });

  final bool lit;
  final bool down;

  /// Drawn all the way back up.
  final VoidCallback? onUp;

  /// The cord inside its own box, above the lantern.
  final double cord;

  /// The farthest it swings from hanging straight on [Sizes.hangCord], each
  /// way (radians).
  static const reach = 0.2;

  static const width = Sizes.hangLantern;

  /// Its box's height on a [cord]: the cord, the lantern and its foot.
  static double heightOn(double cord) => PaperLantern.heightFor(width, cord);

  /// Its whole height on [Sizes.hangCord].
  static final height = heightOn(Sizes.hangCord);

  /// How far above the top of its box its cord starts, for a test.
  @visibleForTesting
  static double reachOf(Element element) =>
      (element as StatefulElement).state is _HangingLanternState
      ? (element.state as _HangingLanternState)._reach
      : 0;

  /// How brightly it burns now, 0 to 1, for a test.
  @visibleForTesting
  static double litOf(Element element) =>
      ((element as StatefulElement).widget as HangingLantern).lit ? 1 : 0;

  @override
  State<HangingLantern> createState() => _HangingLanternState();
}

class _HangingLanternState extends State<HangingLantern>
    with TickerProviderStateMixin {
  late final _drop = AnimationController(vsync: this, value: 0)
    ..addStatusListener(_dropped);
  late final _settle = AnimationController(vsync: this, value: 1);
  late final _smoke = AnimationController(vsync: this, value: 0);
  Animation<double>? _loop;
  var _from = 0.0;
  var _reach = 0.0;
  double? _measured;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _drop.duration = Motion.within(context, Motion.settle);
    _settle.duration = Motion.within(context, Motion.settle * 4);
    _smoke.duration = Motion.within(context, Motion.smoke);
    if (widget.down && _drop.value == 0) unawaited(_drop.forward());
    if (!widget.lit && _smoke.value == 0) unawaited(_smoke.forward());
  }

  @override
  void didUpdateWidget(HangingLantern old) {
    super.didUpdateWidget(old);
    if (widget.down != old.down) {
      unawaited(widget.down ? _drop.forward() : _drop.reverse());
    }
    if (widget.lit == old.lit) return;
    if (widget.lit) {
      _from = 0;
      _settle.value = 1;
      _smoke.value = 0;
      return;
    }
    _from = _scale * _angle(_loop?.value ?? 0);
    unawaited(_settle.forward(from: 0));
    unawaited(_smoke.forward(from: 0));
  }

  void _dropped(AnimationStatus status) {
    if (status != AnimationStatus.dismissed) return;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && _drop.isDismissed) widget.onUp?.call();
      })
      ..ensureVisualUpdate();
  }

  /// Painted [reach] below the edge it hangs from: the cord follows on the
  /// next frame when that changed.
  void _reached(double reach) {
    if ((reach - (_measured ?? _reach)).abs() < 0.5) return;
    _measured = reach;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted || _measured == null) return;
        setState(() => _reach = _measured!);
        _measured = null;
      })
      ..ensureVisualUpdate();
  }

  @override
  void dispose() {
    _drop.dispose();
    _settle.dispose();
    _smoke.dispose();
    super.dispose();
  }

  static double _angle(double t) =>
      HangingLantern.reach * math.sin(2 * math.pi * t);

  /// The swing on this cord's length, so the lantern goes as far each way as
  /// on [Sizes.hangCord].
  double get _scale {
    const w = HangingLantern.width;
    final middle = PaperLantern.capHeight(w) + PaperLantern.bodyHeight(w) / 2;
    return (Sizes.hangCord + middle) / (widget.cord + _reach + middle);
  }

  @override
  Widget build(BuildContext context) {
    final cord = widget.cord + _reach;
    final lantern = RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: widget.lit ? 1 : 0),
        duration: widget.lit
            ? Motion.within(context, Motion.quick)
            : Duration.zero,
        builder: (context, lit, _) =>
            PaperLantern(width: HangingLantern.width, cord: cord, lit: lit),
      ),
    );
    return ExcludeSemantics(
      child: _Measure(
        onReach: _reached,
        child: SizedBox(
          width: HangingLantern.width,
          height: HangingLantern.heightOn(widget.cord),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: -_reach,
                height: HangingLantern.heightOn(cord),
                child: ClipRect(
                  clipper: const _BelowEdge(),
                  child: ListenableBuilder(
                    listenable: _drop,
                    builder: (context, child) =>
                        Offstage(offstage: _drop.isDismissed, child: child),
                    child: SlideTransition(
                      position: _drop.drive(
                        Tween(
                          begin: const Offset(0, -1),
                          end: Offset.zero,
                        ).chain(CurveTween(curve: Motion.curve)),
                      ),
                      child: RotationTransition(
                        alignment: Alignment.topCenter,
                        turns: _settle.drive(_Settling(_from)),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Ambient.continuous(
                              still: 0,
                              period: Motion.swing,
                              curve: Curves.linear,
                              reverse: false,
                              running: widget.lit && widget.down,
                              child: lantern,
                              builder: (context, loop, child) {
                                _loop = loop;
                                return _Swing(
                                  turns: loop.drive(_Swinging(_scale)),
                                  child: child,
                                );
                              },
                            ),
                            if (!widget.lit)
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _Smoke(
                                    rise: _smoke,
                                    cord: cord,
                                    colour: context.ground.text,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tells [onReach] how far below the edge it hangs from it is painted, each
/// time it is painted (a move of what holds it paints it again).
class _Measure extends SingleChildRenderObjectWidget {
  const _Measure({required this.onReach, super.child});

  final ValueChanged<double> onReach;

  @override
  _RenderMeasure createRenderObject(BuildContext context) =>
      _RenderMeasure(onReach);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasure renderObject) =>
      renderObject.onReach = onReach;
}

class _RenderMeasure extends RenderProxyBox {
  _RenderMeasure(this.onReach);

  ValueChanged<double> onReach;

  @override
  void paint(PaintingContext context, Offset offset) {
    onReach(LanternEdge.reachAbove(this));
    super.paint(context, offset);
  }
}

/// A real edge a lantern may hang from: the top and the bottom of its
/// [child] (the cobbles' top, a band's foot, a field's lower edge). A
/// [HangingLantern] under it, within its width, runs its cord up to the
/// nearer of them; with none above, to the top of the screen.
class LanternEdge extends SingleChildRenderObjectWidget {
  const LanternEdge({super.key, super.child});

  static final _edges = <RenderBox>{};

  /// How far [box]'s top lies below the nearest edge above its middle.
  static double reachAbove(RenderBox box) {
    if (!box.hasSize) return 0;
    final at = _onScreen(box);
    final x = at.center.dx;
    var edge = 0.0;
    for (final e in _edges) {
      if (!e.attached || !e.hasSize || identical(e, box)) continue;
      final r = _onScreen(e);
      if (x < r.left || x > r.right) continue;
      for (final y in [r.top, r.bottom]) {
        if (y <= at.top + 0.5 && y > edge) edge = y;
      }
    }
    return math.max(0, at.top - edge);
  }

  static Rect _onScreen(RenderBox box) => MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );

  @override
  RenderProxyBox createRenderObject(BuildContext context) => _RenderEdge();
}

class _RenderEdge extends RenderProxyBox {
  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    LanternEdge._edges.add(this);
  }

  @override
  void detach() {
    LanternEdge._edges.remove(this);
    super.detach();
  }
}

/// The swing, in turns, at the loop's value, [scale]d to the cord's length.
class _Swinging extends Animatable<double> {
  const _Swinging(this.scale);

  final double scale;

  @override
  double transform(double t) =>
      scale * _HangingLanternState._angle(t) / (2 * math.pi);
}

/// Turns its child about the top of its cord by [turns] in paint alone, so a
/// swing's frame builds and lays out nothing (a rebuild under a
/// `LayoutBuilder` would lay out, and so paint, the whole screen).
class _Swing extends SingleChildRenderObjectWidget {
  const _Swing({required this.turns, super.child});

  final Animation<double> turns;

  @override
  _RenderSwing createRenderObject(BuildContext context) => _RenderSwing(turns);

  @override
  void updateRenderObject(BuildContext context, _RenderSwing renderObject) =>
      renderObject.turns = turns;
}

class _RenderSwing extends RenderProxyBox {
  _RenderSwing(this._turns);

  Animation<double> _turns;

  set turns(Animation<double> value) {
    if (value == _turns) return;
    if (attached) {
      _turns.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _turns = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _turns.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _turns.removeListener(markNeedsPaint);
    super.detach();
  }

  Matrix4 get _turn {
    final middle = size.width / 2;
    return Matrix4.translationValues(middle, 0, 0)
      ..rotateZ(_turns.value * 2 * math.pi)
      ..multiply(Matrix4.translationValues(-middle, 0, 0));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _turn,
      super.paint,
      oldLayer: layer is TransformLayer ? layer! as TransformLayer : null,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.multiply(_turn);
}

/// Going out: from the angle it was at, a swing that dies away to hanging
/// straight, as a correction under the held loop (which stays at [from]).
class _Settling extends Animatable<double> {
  const _Settling(this.from);

  final double from;

  @override
  double transform(double t) {
    final left = (1 - t) * (1 - t);
    final angle = from * left * math.cos(2 * math.pi * t * 1.5) - from;
    return angle / (2 * math.pi);
  }
}

/// Cuts off what is above the top edge only: the cord comes from behind the
/// edge it hangs from, and the swing is free on both sides.
class _BelowEdge extends CustomClipper<Rect> {
  const _BelowEdge();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-size.height, 0, size.width + size.height, size.height * 2);

  @override
  bool shouldReclip(_BelowEdge old) => false;
}

/// One curl of smoke from the lantern's cap, under a [cord] this long: small
/// puffs of paper, one after another up the curl, the whole rising a little
/// and thinning away as [rise] runs once, so the lantern then hangs still
/// and out.
class _Smoke extends CustomPainter {
  _Smoke({required this.rise, required this.cord, required this.colour})
    : super(repaint: rise);

  final Animation<double> rise;
  final double cord;
  final Color colour;

  static const _puffs = [
    (Offset(0.18, 0), 0.1),
    (Offset(0.34, -0.14), 0.13),
    (Offset(0.2, -0.3), 0.15),
    (Offset(0.4, -0.44), 0.17),
  ];

  /// The share of the rise in which the curl is drawn; it thins away after.
  static const _curled = 0.6;

  @override
  void paint(Canvas canvas, Size size) {
    final t = rise.value;
    if (t == 0 || t == 1) return;
    final w = size.width;
    final cap = Offset(w / 2, cord - Space.xxs - Space.sm * t);
    final curl = (t / _curled).clamp(0.0, 1.0);
    final left = ((1 - t) / (1 - _curled)).clamp(0.0, 1.0);
    for (final (i, (at, r)) in _puffs.indexed) {
      final shown = (curl * _puffs.length - i).clamp(0.0, 1.0);
      if (shown == 0) continue;
      canvas.drawCircle(
        cap + at * w,
        r * w * (0.6 + 0.4 * shown),
        Paint()
          ..color = colour.withValues(
            alpha: 0.55 * shown * left * (1 - i * 0.15),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_Smoke old) =>
      old.rise != rise || old.cord != cord || old.colour != colour;
}

/// Where a screen's lantern hangs when something on it is lost and nothing
/// there shows a lantern of its own (the server out of reach, said by the
/// table's banner over every screen): over [child], the screen's foot (its
/// buttons, the cobbles under them), so it never lies on a card, a name or
/// a control. It is let down out, with its one curl of smoke, while
/// anything is lost ([LostRegistration]) and no [LostSign] with its "Try
/// again", nor a `Waiting`, shows a lantern; when nothing is lost any more
/// it relights and is drawn up, and only then gives its room back. It never
/// widens [child]: the foot's own alignment still places its buttons.
class LanternHook extends StatefulWidget {
  const LanternHook({super.key, required this.child});

  final Widget child;

  /// How many lost signs show no lantern of their own.
  static final lost = ValueNotifier<int>(0);

  /// How many signs show a lantern of their own.
  static final owned = ValueNotifier<int>(0);

  @override
  State<LanternHook> createState() => _LanternHookState();
}

class _LanternHookState extends State<LanternHook> {
  var _shown = false;
  var _down = false;

  @override
  void initState() {
    super.initState();
    LanternHook.lost.addListener(_later);
    LanternHook.owned.addListener(_later);
    _later();
  }

  void _later() {
    SchedulerBinding.instance
      ..addPostFrameCallback((_) => _changed())
      ..ensureVisualUpdate();
  }

  bool get _out => LanternHook.lost.value > 0 && LanternHook.owned.value == 0;

  void _changed() {
    if (!mounted) return;
    final out = _out;
    if (out == (_shown && _down)) return;
    setState(() {
      _down = out;
      if (out) _shown = true;
    });
  }

  @override
  void dispose() {
    LanternHook.lost.removeListener(_later);
    LanternHook.owned.removeListener(_later);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (_shown)
        Padding(
          padding: const EdgeInsets.only(bottom: Space.sm),
          child: HangingLantern(
            lit: !_down,
            down: _down,
            cord: Space.xs,
            onUp: () => setState(() => _shown = false),
          ),
        ),
      widget.child,
    ],
  );
}

/// Counts [State]s that are lost ([lostNow]) or show a lantern of their own
/// ([ownsLantern]) for every [LanternHook], while they are mounted.
mixin LostRegistration<T extends StatefulWidget> on State<T> {
  var _lost = false;
  var _owns = false;

  /// Whether this counts as lost with no lantern of its own.
  bool get lostNow;

  /// Whether this shows a lantern of its own (no hook hangs another).
  bool get ownsLantern => false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final lost = lostNow;
    final owns = ownsLantern;
    if (lost != _lost) LanternHook.lost.value += lost ? 1 : -1;
    if (owns != _owns) LanternHook.owned.value += owns ? 1 : -1;
    _lost = lost;
    _owns = owns;
  }

  @override
  void dispose() {
    if (_lost) LanternHook.lost.value -= 1;
    if (_owns) LanternHook.owned.value -= 1;
    _lost = false;
    _owns = false;
    super.dispose();
  }
}
