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
/// hanging on its cord from the edge above where it is laid (cut off there,
/// so it comes from behind that edge), let down when [down] turns true and
/// drawn back up when it turns false.
///
/// [lit]: it burns and swings gently, about the top of its cord, for as long
/// as it is lit and down. Out: the light dies, the swing settles to still,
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
  });

  final bool lit;
  final bool down;

  /// Drawn all the way back up.
  final VoidCallback? onUp;

  /// The farthest it swings from hanging straight, each way (radians).
  static const reach = 0.2;

  static const width = Sizes.hangLantern;

  /// Its whole height: cord, lantern and foot.
  static final height = PaperLantern.heightFor(width, Sizes.hangCord);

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
    _from = _angle(_loop?.value ?? 0);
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

  @override
  void dispose() {
    _drop.dispose();
    _settle.dispose();
    _smoke.dispose();
    super.dispose();
  }

  static double _angle(double t) =>
      HangingLantern.reach * math.sin(2 * math.pi * t);

  @override
  Widget build(BuildContext context) {
    final lantern = RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: widget.lit ? 1 : 0),
        duration: Motion.within(context, Motion.quick),
        builder: (context, lit, _) => PaperLantern(
          width: HangingLantern.width,
          cord: Sizes.hangCord,
          lit: lit,
        ),
      ),
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: HangingLantern.width,
        height: HangingLantern.height,
        child: ClipRect(
          clipper: const _BelowEdge(),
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
                        turns: loop.drive(const _Swinging()),
                        child: child,
                      );
                    },
                  ),
                  if (!widget.lit)
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _Smoke(
                          rise: _smoke,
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
    );
  }
}

/// The swing, in turns, at the loop's value.
class _Swinging extends Animatable<double> {
  const _Swinging();

  @override
  double transform(double t) => _HangingLanternState._angle(t) / (2 * math.pi);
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

/// One curl of smoke from the lantern's cap: small puffs of paper, one after
/// another up the curl, the whole rising a little and thinning away as
/// [rise] runs once, so the lantern then hangs still and out.
class _Smoke extends CustomPainter {
  _Smoke({required this.rise, required this.colour}) : super(repaint: rise);

  final Animation<double> rise;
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
    final cap = Offset(w / 2, Sizes.hangCord - Space.xxs - Space.sm * t);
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
  bool shouldRepaint(_Smoke old) => old.rise != rise || old.colour != colour;
}

/// Where a screen's lantern hangs (`ScreenFrame` lays one round its body):
/// [reach] above the body's top, the edge it hangs from (the band's foot,
/// the top of the screen), at the body's end. It is let down while anything
/// under it is lost ([LostSign]) and no [Waiting] under it shows a lantern
/// of its own; it goes out once down, and relights and is drawn up when
/// nothing is lost any more.
class LanternHook extends StatefulWidget {
  const LanternHook({
    super.key,
    required this.reach,
    this.inset = Space.md,
    required this.child,
  });

  final double reach;

  /// How far in from the body's end it hangs.
  final double inset;
  final Widget child;

  /// The hook [context] is under, if any.
  static LanternHookState? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_HookScope>()?.hook;

  /// Lost signs under no hook (the table's own banner, over every screen):
  /// every hook shows them.
  static final loose = ValueNotifier<int>(0);

  @override
  State<LanternHook> createState() => LanternHookState();
}

class LanternHookState extends State<LanternHook> {
  final _lost = <Object>{};
  final _own = <Object>{};
  var _shown = false;
  var _lit = true;
  var _down = false;
  Timer? _next;

  /// [who] is lost (true) or no longer (false).
  void lost(Object who, bool on) =>
      _later(() => on ? _lost.add(who) : _lost.remove(who));

  /// [who] shows a lantern of its own (true) or no longer (false).
  void own(Object who, bool on) =>
      _later(() => on ? _own.add(who) : _own.remove(who));

  void _later(VoidCallback change) {
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        change();
        _changed();
      })
      ..ensureVisualUpdate();
  }

  @override
  void initState() {
    super.initState();
    LanternHook.loose.addListener(_changed);
    SchedulerBinding.instance.addPostFrameCallback((_) => _changed());
  }

  bool get _out =>
      (_lost.isNotEmpty || LanternHook.loose.value > 0) && _own.isEmpty;

  void _changed() {
    if (!mounted) return;
    final out = _out;
    if (out == (_shown && _down)) return;
    _next?.cancel();
    if (out) {
      _shown = true;
      _down = true;
      _lit = true;
      _next = Timer(Motion.within(context, Motion.settle), () {
        if (mounted) setState(() => _lit = false);
      });
    } else {
      _lit = true;
      _next = Timer(Motion.within(context, Motion.quick), () {
        if (mounted) setState(() => _down = false);
      });
    }
    setState(() {});
  }

  @override
  void dispose() {
    _next?.cancel();
    LanternHook.loose.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _HookScope(
    hook: this,
    child: Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        widget.child,
        if (_shown)
          PositionedDirectional(
            top: -widget.reach,
            end: widget.inset,
            child: IgnorePointer(
              child: HangingLantern(
                lit: _lit,
                down: _down,
                onUp: () => setState(() => _shown = false),
              ),
            ),
          ),
      ],
    ),
  );
}

class _HookScope extends InheritedWidget {
  const _HookScope({required this.hook, required super.child});

  final LanternHookState hook;

  @override
  bool updateShouldNotify(_HookScope old) => old.hook != hook;
}

/// Tells the [LanternHook] above [context] (or every hook, when there is
/// none) that something is lost while it is mounted.
mixin LostRegistration<T extends StatefulWidget> on State<T> {
  LanternHookState? _hook;
  var _loose = false;
  var _on = false;
  var _owned = false;

  /// Whether this counts as lost now (else it shows a lantern of its own).
  bool get lostNow;

  /// Whether this shows a lantern of its own (the frame's stays up).
  bool get ownsLantern => false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final hook = LanternHook.of(context);
    if (hook != _hook) {
      _leave();
      _hook = hook;
    }
    _sync();
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final on = lostNow;
    final hook = _hook;
    if (hook != null) {
      if (ownsLantern != _owned) hook.own(this, ownsLantern);
      if (on != _on) hook.lost(this, on);
    } else if (on != _loose) {
      _loose = on;
      _later(on ? 1 : -1);
    }
    _on = on;
    _owned = hook != null && ownsLantern;
  }

  void _leave() {
    if (_on) _hook?.lost(this, false);
    if (_owned) _hook?.own(this, false);
    if (_loose) _later(-1);
    _loose = false;
    _on = false;
    _owned = false;
  }

  static void _later(int by) {
    SchedulerBinding.instance
      ..addPostFrameCallback((_) => LanternHook.loose.value += by)
      ..ensureVisualUpdate();
  }

  @override
  void dispose() {
    _leave();
    super.dispose();
  }
}
