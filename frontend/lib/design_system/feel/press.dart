import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import 'contact_stub.dart' if (dart.library.js_interop) 'contact_web.dart';
import 'control_taps.dart';
import 'press_layer.dart';
import 'press_paint.dart';

export 'press_layer.dart';

/// Draws a part's own answer to a finger: [press] runs from 0 (at rest) to 1
/// (all the way down). Hand it to a paint-only layer ([PressSink],
/// [PressFade], a `CustomPainter`'s `repaint:`), never to a rebuild of
/// [child]: the builder runs when the part is built, not on every frame.
typedef PressBuilder =
    Widget Function(
      BuildContext context,
      Animation<double> press,
      Widget? child,
    );

/// A part presses as the finger lands and rises on lift, cancel or slide
/// away (docs/design/feel.md, principle 1). Its [Listener] watches the
/// pointer without entering the gesture arena or delaying the detector.
///
/// Touch gets full depth on the first frame. Other pointers start one frame
/// into [Motion.press] and follow [Motion.curve]. Release uses [Motion.quick]
/// and [Motion.land] for a slight spring past rest. Reduced motion cuts
/// between states with no travel. Even a tap released before the first
/// frame gets one frame down.
///
/// [PressHandedOver] gives the finger to a hold once its face shows.
/// Locked buttons still press to explain what is missing. Set [enabled]
/// false for parts that must stay still, such as dimmed vote rows.
/// [held] keeps a pending tap down. Only [onAgain] can take another tap
/// on that part, as when taking back Ready.
///
/// [PressLayer] isolates repaints while pressed or settling and removes
/// the boundary at rest.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.builder,
    this.child,
    this.enabled = true,
    this.holds = false,
    this.held = false,
    this.onAgain,
    this.contactEnabled = true,
    this.onContact,
  });

  /// The part drawn with its press; [child] is passed through untouched.
  final PressBuilder builder;
  final Widget? child;

  /// Whether a finger presses it at all.
  final bool enabled;

  /// A hold (`HoldToReveal`): the press lasts until the finger lifts or is
  /// cancelled, wherever it wanders. A tap (the default) also comes back up
  /// when the finger travels past the tap's own slop (`computeHitSlop`) from
  /// where it landed, measured on the screen as the tap inside measures it:
  /// the point where that tap is cancelled and a scroll may take over. A
  /// finger just past the part's edge but within the slop still taps, so it
  /// stays down.
  final bool holds;

  /// Down without a finger, until this ends.
  final bool held;

  /// Told true the moment a finger lands on it while it is [held], false once
  /// that finger lifts, slides off or is cancelled; null, nothing hears it.
  final ValueChanged<bool>? onAgain;

  /// Waiting controls still depress but don't start a new impression.
  /// The tap which made the control wait can finish showing its contact.
  final bool contactEnabled;

  /// Optional contact feedback for a new press. Returns its cancellation.
  final VoidCallback? Function(BuildContext)? onContact;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable>
    with SingleTickerProviderStateMixin {
  // Unbounded: the settle dips just under rest.
  late final AnimationController _press = AnimationController.unbounded(
    vsync: this,
    value: widget.held ? 1 : 0,
  );

  /// The finger that pressed (the first one down; others are ignored), and
  /// where on the screen it landed.
  int? _pointer;
  VoidCallback? _clearContact;
  Offset _from = Offset.zero;

  /// Reduce motion: which down the next frame draws, and whether the lift
  /// came before it (it is kept until that frame is done).
  var _downs = 0;
  var _drawn = true;
  var _liftKept = false;

  // Read when they change, never in a pointer handler.
  var _reduced = false;
  DeviceGestureSettings? _gestures;
  var _rate = 0.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (PressHandedOver.of(context) && _pointer != null) _release();
    _reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _gestures = MediaQuery.maybeGestureSettingsOf(context);
    _rate = View.maybeOf(context)?.display.refreshRate ?? 0;
  }

  /// The share of [Motion.press] one frame of this display takes: where the
  /// press stands on the first frame drawn after the finger lands. A display
  /// that does not say its rate gets the whole press at once.
  double get _firstFrame {
    final rate = _rate;
    if (rate <= 0) return 1;
    final frame = Duration.microsecondsPerSecond / rate;
    return math.min(1, frame / Motion.press.inMicroseconds);
  }

  /// The last finger's down a part took: the innermost part under a finger
  /// hears it first and takes the press alone, as its detector takes the tap
  /// (a role card on the table's panel presses, not the panel round it).
  static PointerEvent? _taken;

  // A pointer handler can outlive the part: the finger that pressed it is
  // still routed to its listener after a rebuild took it away.
  void _down(PointerDownEvent event) {
    if (!mounted || !widget.enabled) return;
    if (event.buttons & kPrimaryButton == 0) return;
    // Each listener hears its own transformed copy of the one down.
    final down = event.original ?? event;
    if (identical(down, _taken)) return;
    // Taken before a second finger is ignored: the part round stays up.
    _taken = down;
    if (_pointer != null || (widget.held && widget.onAgain == null)) return;
    _pointer = event.pointer;
    _from = event.position;
    if (widget.held) {
      widget.onAgain!(true);
      return;
    }
    _cancelContact();
    if (widget.contactEnabled) _showContact(event);
    if (_reduced) {
      _press.value = 1;
      _drawn = false;
      _liftKept = false;
      final down = ++_downs;
      SchedulerBinding.instance.addPostFrameCallback((_) => _frameDone(down));
      return;
    }
    // A tap can finish before a slow renderer draws a second frame.
    // Keep the spring on release, but spend no ticks easing into contact.
    if (event.kind == PointerDeviceKind.touch) {
      _press.value = 1;
      return;
    }
    final from = _press.value;
    final head = _firstFrame;
    final start = Motion.curve.transform(head);
    _press.value = from + (1 - from) * start;
    if (head >= 1) return;
    _press.animateTo(
      1,
      duration: Motion.press * (1 - head),
      curve: _Rest(Motion.curve, head, start),
    );
  }

  void _showContact(PointerDownEvent event) {
    final contact = widget.onContact;
    _clearContact = contact != null
        ? contact(context)
        : event.kind == PointerDeviceKind.touch
        ? contactInk(context, event.position)
        : null;
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer || widget.holds) return;
    // The tap's own slop for this kind of pointer, on the screen: past it the
    // tap inside is cancelled, so the press comes up with it.
    if ((event.position - _from).distance >
        computeHitSlop(event.kind, _gestures)) {
      _release();
    }
  }

  void _end(PointerEvent event) {
    if (event.pointer != _pointer) return;
    final lifted = event is PointerUpEvent && mounted;
    if (lifted) ControlTaps.instance.lifted(context);
    // A quick tap can lift before paint. Keep its cancellation until the
    // next contact or interruption, even after giving the press back.
    _release(keepContact: lifted);
  }

  void _cancelContact() {
    final clear = _clearContact;
    _clearContact = null;
    clear?.call();
  }

  void _release({bool keepContact = false}) {
    if (!keepContact) _cancelContact();
    _pointer = null;
    if (!mounted) return;
    if (widget.held) {
      widget.onAgain?.call(false);
      return;
    }
    if (_reduced) {
      // Down and up before a frame: the frame still draws it down.
      if (_drawn) {
        _press.value = 0;
      } else {
        _liftKept = true;
      }
      return;
    }
    _press.animateTo(0, duration: Motion.quick, curve: Motion.land);
  }

  /// The frame after a reduce-motion down is drawn: a lift kept for it goes
  /// to rest now (the next frame draws it).
  void _frameDone(int down) {
    if (down != _downs) return;
    _drawn = true;
    if (!_liftKept || !mounted) return;
    _liftKept = false;
    if (_pointer == null) _press.value = 0;
  }

  @override
  void didUpdateWidget(Pressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    // On a quick tap the button can start waiting before the browser paints
    // even once. Let a lifted impression expire. Still cancel an interrupted
    // press and clear everything when the control itself becomes disabled.
    if (!widget.enabled || (!widget.contactEnabled && _pointer != null)) {
      _cancelContact();
    }
    if (widget.held && !oldWidget.held) {
      _stayDown();
    } else if ((oldWidget.held && !widget.held) ||
        (!widget.enabled && _pointer != null)) {
      _release();
    }
  }

  void _stayDown() {
    _pointer = null;
    _liftKept = false;
    if (_reduced || _press.value == 1) {
      _press.value = 1; // Down already: nothing left to run.
    } else {
      _press.animateTo(1, duration: Motion.press, curve: Motion.curve);
    }
  }

  @override
  void dispose() {
    // The original hit test can still deliver a lift or cancel.
    _pointer = null;
    _cancelContact();
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PressLayer(
    press: _press,
    child: Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _end,
      onPointerCancel: _end,
      child: widget.builder(context, _press.view, widget.child),
    ),
  );
}

/// The press of the part a piece is drawn in, for a piece deep inside it
/// that draws its own share of it (04's hero sinking toward its shadow,
/// under `PaperFlip`). Hand it to paint only, as a [PressBuilder]'s.
class PressScope extends InheritedWidget {
  const PressScope({super.key, required this.press, required super.child});

  final Animation<double> press;

  /// The press round [context]; null outside one.
  static Animation<double>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PressScope>()?.press;

  @override
  bool updateShouldNotify(PressScope old) => old.press != press;
}

/// A part's ink dimmed by a press, by paint alone: [child] is drawn at full
/// ink at rest and at [to] all the way down. Only while the press dims it is
/// there an opacity layer; at rest there is none and no repaint boundary
/// either (a `FadeTransition` is one whenever it is visible), so the part
/// draws exactly as it would without it. It dims under reduce motion too (a
/// tint is not a travel).
class PressFade extends SingleChildRenderObjectWidget {
  const PressFade({
    super.key,
    required this.press,
    required this.to,
    super.child,
  });

  final Animation<double> press;

  /// The opacity all the way down.
  final double to;

  @override
  RenderPressFade createRenderObject(BuildContext context) =>
      RenderPressFade(press: press, to: to);

  @override
  void updateRenderObject(BuildContext context, RenderPressFade renderObject) {
    renderObject
      ..press = press
      ..to = to;
  }
}

/// [PressFade]'s render object: it repaints when the press moves, and needs
/// a layer of its own only while the press dims it.
class RenderPressFade extends RenderProxyBox {
  RenderPressFade({required Animation<double> press, required double to})
    : _press = press,
      _to = to;

  Animation<double> _press;
  set press(Animation<double> value) {
    if (value == _press) return;
    if (attached) _press.removeListener(_moved);
    _press = value;
    if (attached) _press.addListener(_moved);
    _moved();
  }

  double _to;
  set to(double value) {
    if (value == _to) return;
    _to = value;
    _moved();
  }

  /// The alpha drawn now: 255 at rest (and in the settle just past it).
  int get _alpha {
    final opacity = 1 + (_to - 1) * _press.value;
    return Color.getAlphaFromOpacity(opacity.clamp(0.0, 1.0));
  }

  var _dimmed = false;

  /// Whether it draws its child dimmed by the press now (a test reads it).
  @visibleForTesting
  bool get drawsPressed => _alpha != 255;

  void _moved() {
    final dimmed = _alpha != 255;
    if (dimmed != _dimmed) {
      _dimmed = dimmed;
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null && _dimmed;

  final _layer = LayerHandle<OpacityLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _press.addListener(_moved);
    _dimmed = _alpha != 255;
  }

  @override
  void detach() {
    _press.removeListener(_moved);
    super.detach();
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final alpha = _alpha;
    if (alpha == 255 || !_dimmed) {
      _layer.layer = null;
      context.paintChild(child, offset);
      return;
    }
    _layer.layer = context.pushOpacity(
      offset,
      alpha,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: _layer.layer,
    );
  }
}

/// The rest of [curve] after its first [head] of time (where it stood at
/// [start]), stretched to run 0 to 1: the press after its first frame.
class _Rest extends Curve {
  const _Rest(this.curve, this.head, this.start);

  final Curve curve;
  final double head;
  final double start;

  @override
  double transformInternal(double t) =>
      (curve.transform(head + (1 - head) * t) - start) / (1 - start);
}

/// The common paper answer to a press, drawn by paint alone: the part sinks
/// by [by] (into its shadow) and shrinks by [shrink] of its size, both times
/// the press. Nothing below it is rebuilt or laid out again, and its hit
/// area and layout stay where they rest. With reduce motion nothing moves:
/// pair it with a colour change (a tint, a [PressFade]) the part draws
/// itself.
class PressSink extends SingleChildRenderObjectWidget {
  const PressSink({
    super.key,
    required this.press,
    this.by = Offset.zero,
    this.shrink = 0,
    super.child,
  });

  final Animation<double> press;
  final Offset by;
  final double shrink;

  /// The kit's small dip, for a part with no shadow to sink into (an
  /// outlined button, a glyph): down by a hairline.
  static const dip = Offset(0, Space.hairline);

  bool _still(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderPressSink(
    press: press,
    by: by,
    shrink: shrink,
    still: _still(context),
  );

  @override
  void updateRenderObject(BuildContext context, RenderPressSink renderObject) {
    renderObject
      ..press = press
      ..by = by
      ..shrink = shrink
      ..still = _still(context);
  }
}

/// [PressSink]'s render object: it repaints when the press moves, and only
/// then; it never lays out again.
class RenderPressSink extends RenderProxyBox {
  RenderPressSink({
    required Animation<double> press,
    required Offset by,
    required double shrink,
    required bool still,
  }) : _press = press,
       _by = by,
       _shrink = shrink,
       _still = still;

  Animation<double> _press;
  set press(Animation<double> value) {
    if (value == _press) return;
    if (attached) _press.removeListener(markNeedsPaint);
    _press = value;
    if (attached) _press.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  Offset _by;
  set by(Offset value) {
    if (value == _by) return;
    _by = value;
    markNeedsPaint();
  }

  double _shrink;
  set shrink(double value) {
    if (value == _shrink) return;
    _shrink = value;
    markNeedsPaint();
  }

  bool _still;
  set still(bool value) {
    if (value == _still) return;
    _still = value;
    markNeedsPaint();
  }

  final _layer = LayerHandle<TransformLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _press.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _press.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
  }

  /// Where the child is drawn now: null at rest (and with reduce motion).
  Matrix4? get _transform {
    final press = _still ? 0.0 : _press.value;
    if (press == 0 || (_by == Offset.zero && _shrink == 0)) return null;
    final centre = size.center(Offset.zero);
    final scale = 1 - _shrink * press;
    final moved = centre + _by * press;
    return Matrix4.translationValues(moved.dx, moved.dy, 0)
      ..multiply(Matrix4.diagonal3Values(scale, scale, 1))
      ..multiply(Matrix4.translationValues(-centre.dx, -centre.dy, 0));
  }

  /// Whether it draws its child moved by the press now (a test reads it).
  @visibleForTesting
  bool get drawsPressed => _transform != null;

  /// The child is placed where it is drawn (an overlay that follows it, a
  /// test that reads where it is); it is still hit where it rests.
  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (_transform case final moved?) transform.multiply(moved);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final transform = _transform;
    if (transform == null) {
      _layer.layer = null;
      context.paintChild(child, offset);
      return;
    }
    _layer.layer = context.pushTransform(
      needsCompositing,
      offset,
      transform,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: _layer.layer,
    );
  }
}
