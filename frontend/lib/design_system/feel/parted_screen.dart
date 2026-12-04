import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import 'part_mark.dart';
import 'phase_change.dart';

/// One screen in a change, its parts ([ChangePart]) moved by the change's
/// beats ([PhaseChange.runs]). A part folds flat where it stands, turning
/// back on its bottom edge as a hinge, its far edge drawn smaller
/// ([Sizes.eye]); stands up there; or fades. The ground fades in its own
/// paint (`ChangeScope.ground`). At rest, and in a change that names no
/// parts, the screen is painted as it is.
///
/// Nothing that moves is drawn again: a part's face is its own kept layer,
/// only moved and turned, its face shown the whole way. A leaving part whose
/// beat [Beat.reshape]s takes the outline of the arriving screen's part of
/// its name ([pair]) as it folds. A touch lands where things rest.
class PartedScreen extends StatefulWidget {
  const PartedScreen({
    super.key,
    required this.change,
    required this.clock,
    required this.leaving,
    this.pair,
    required this.child,
  });

  final PhaseChange? change;
  final Animation<double> clock;
  final bool leaving;
  final PartPair? pair;
  final Widget child;

  @override
  State<PartedScreen> createState() => _PartedScreenState();
}

class _PartedScreenState extends State<PartedScreen> {
  final _roll = PartRoll();

  @override
  Widget build(BuildContext context) {
    return _Frame(
      roll: _roll,
      change: widget.change,
      clock: widget.clock,
      leaving: widget.leaving,
      pair: widget.pair,
      child: RepaintBoundary(
        child: ChangeScope(
          change: widget.change,
          clock: widget.clock,
          leaving: widget.leaving,
          roll: _roll,
          child: widget.child,
        ),
      ),
    );
  }
}

/// The two screens of one change, each told the other: a leaving part
/// that reshapes finds its arriving twin here.
class PartPair {
  final _screens = <RenderPartedScreen>{};

  /// The other screen's one part named [name] and its place in [screen],
  /// laid out; null when it has none, or more than one.
  Rect? twin(RenderPartedScreen screen, Object name) {
    for (final other in _screens) {
      if (other == screen || !other.attached || !other.hasSize) continue;
      final marks = [
        for (final mark in other._roll.marks)
          if (mark.name == name && mark.attached && mark.hasSize) mark,
      ];
      if (marks.length != 1) return null;
      return MatrixUtils.transformRect(
        marks.single.getTransformTo(screen),
        Offset.zero & marks.single.size,
      );
    }
    return null;
  }
}

class _Frame extends SingleChildRenderObjectWidget {
  const _Frame({
    required this.roll,
    required this.change,
    required this.clock,
    required this.leaving,
    required this.pair,
    super.child,
  });

  final PartRoll roll;
  final PhaseChange? change;
  final Animation<double> clock;
  final bool leaving;
  final PartPair? pair;

  @override
  RenderPartedScreen createRenderObject(BuildContext context) =>
      RenderPartedScreen._(roll)
        ..change = change
        ..clock = clock
        ..leaving = leaving
        ..pair = pair;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderPartedScreen renderObject,
  ) => renderObject
    ..change = change
    ..clock = clock
    ..leaving = leaving
    ..pair = pair;
}

/// How a part, or the ground, looks at a moment of its change.
class PartLook {
  const PartLook({this.height = 1, this.alpha = 1, this.moving = false});

  static const up = PartLook();
  static const gone = PartLook(height: 0, alpha: 0);

  /// Its height as a share of its own, toward its bottom edge: 0 flat, 1
  /// standing (standing up passes 1 a little).
  final double height;
  final double alpha;
  final bool moving;

  /// How much a control in it can be read and used: standing still, all.
  double get ink => alpha * (1 - (height - 1).abs()).clamp(0, 1);

  /// How far it is turned back on its hinge from upright, in radians, for
  /// it to stand [height] of its own: flat at a right angle, and leaning
  /// toward the eye a little while it stands past upright.
  double get tilt =>
      height <= 1 ? math.acos(height.clamp(0, 1)) : -(height - 1) * math.pi / 2;
}

class _Part {
  const _Part(
    this.mark,
    this.transform,
    this.rect,
    this.alpha,
    this.depth,
    this.look,
    this.twin,
  );

  final RenderPartMark mark;
  final Matrix4 transform;
  final Rect rect;
  final double alpha;

  /// How many parts it sits in: drawn over them.
  final int depth;
  final PartLook look;

  /// Where it goes as it folds (its twin's place) and how far it is there.
  final (Rect, double)? twin;
}

class _Parts {
  const _Parts(this.parts, this.ground);

  final List<_Part> parts;
  final PartLook ground;
}

/// The render side of [PartedScreen]: where the parts are, how each looks
/// now. Tests and the act-time measure read [inkOver].
class RenderPartedScreen extends RenderProxyBox {
  RenderPartedScreen._(this._roll) {
    _roll.apart = _apart;
  }

  final PartRoll _roll;

  PhaseChange? _change;
  set change(PhaseChange? change) {
    if (change == _change) return;
    _change = change;
    _seen.clear();
    _review();
  }

  /// Arriving: where the change's clock was, going forward, when each part
  /// was first laid out in it. A part stands no earlier: one that comes
  /// with its data (after a hold) stands from there, never in whole.
  final _seen = <Object, double>{};

  Animation<double> _clock = kAlwaysCompleteAnimation;
  set clock(Animation<double> clock) {
    if (clock == _clock) return;
    if (attached) _clock.removeListener(_review);
    _clock = clock;
    _seen.clear();
    if (attached) _clock.addListener(_review);
    _review();
  }

  bool _leaving = false;
  set leaving(bool leaving) {
    if (leaving == _leaving) return;
    _leaving = leaving;
    _review();
  }

  PartPair? _pair;
  set pair(PartPair? pair) {
    if (pair == _pair) return;
    if (attached) _pair?._screens.remove(this);
    _pair = pair;
    if (attached) _pair?._screens.add(this);
  }

  /// What was drawn at the last review: painted again when it changes.
  _Parts? _drawn;

  /// The marks drawn apart at the last review.
  var _marksApart = <RenderPartMark>{};

  bool _apart(RenderPartMark mark) =>
      _marksApart.contains(mark) && _placed(mark);

  static bool _placed(RenderPartMark mark) =>
      mark.attached && mark.hasSize && mark.child != null;
  final _layers =
      <
        RenderPartMark,
        (LayerHandle<TransformLayer>, LayerHandle<OpacityLayer>)
      >{};

  bool get _active => _change?.parted ?? false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _clock.addListener(_review);
    _pair?._screens.add(this);
  }

  @override
  void detach() {
    _clock.removeListener(_review);
    _pair?._screens.remove(this);
    super.detach();
  }

  @override
  void dispose() {
    _dropLayers();
    super.dispose();
  }

  void _dropLayers() {
    for (final (transform, opacity) in _layers.values) {
      transform.layer = null;
      opacity.layer = null;
    }
    _layers.clear();
  }

  @override
  void performLayout() {
    super.performLayout();
    invokeLayoutCallback<BoxConstraints>((_) => _review());
  }

  /// The screen's parts and how each is now, with its ground.
  _Parts _parts() {
    final change = _change;
    if (change == null || !hasSize || !_active) {
      return const _Parts([], PartLook.up);
    }
    final placed = <(RenderPartMark, Matrix4, Rect, double, int)>[];
    for (final mark in _roll.marks) {
      if (!_placed(mark)) continue;
      if (_place(mark) case (final transform, final alpha, final depth)) {
        final rect = MatrixUtils.transformRect(
          transform,
          Offset.zero & mark.size,
        );
        placed.add((mark, transform, rect, alpha, depth));
      }
    }
    placed.sort((a, b) {
      final top = a.$3.top.compareTo(b.$3.top);
      return top != 0 ? top : a.$3.left.compareTo(b.$3.left);
    });
    final groups = <(Object, double)>[];
    final groupOf = <int>[];
    for (final (mark, _, rect, _, _) in placed) {
      var at = groups.indexWhere(
        (group) => group.$1 == mark.name && (group.$2 - rect.top).abs() <= 1,
      );
      if (at < 0) {
        at = groups.length;
        groups.add((mark.name, rect.top));
      }
      groupOf.add(at);
    }
    final t = _clock.value;
    final forward = _clock.status == AnimationStatus.forward;
    final runs = [
      for (final (i, run) in change.runs([
        for (final group in groups) group.$1,
      ], leaving: _leaving).indexed)
        _leaving || run == null
            ? run
            : run.from(_seen.putIfAbsent(groups[i].$1, () => forward ? t : 0)),
    ];
    final groundRun =
        change.groundRun(leaving: _leaving) ??
        (groups.isEmpty
            ? change.runs(const [null], leaving: _leaving).single
            : null);
    return _Parts([
      for (final (i, (mark, transform, rect, alpha, depth)) in placed.indexed)
        _Part(
          mark,
          transform,
          rect,
          alpha,
          depth,
          _look(runs[groupOf[i]], t, ground: false),
          _twin(mark, runs[groupOf[i]], t, change),
        ),
    ], _look(groundRun, t, ground: true));
  }

  /// A leaving part that reshapes: its twin's place, and how far toward it
  /// it is ([Motion.reshape] from the start of its run, on [Motion.climb]).
  (Rect, double)? _twin(
    RenderPartMark mark,
    PartRun? run,
    double t,
    PhaseChange change,
  ) {
    if (!_leaving || run == null || !run.beat.reshape) return null;
    final place = _pair?.twin(this, mark.name);
    if (place == null) return null;
    final whole = change.length.inMicroseconds;
    final span = Motion.reshape.inMicroseconds / whole;
    final k = span <= 0 ? 1.0 : ((t - run.start) / span).clamp(0.0, 1.0);
    return (place, Motion.climb.transform(k));
  }

  /// How [mark] is drawn from this box: the transform to its place, the
  /// share of ink what it sits in leaves it, and how many parts it sits in
  /// (each moves on its own, drawn over the part it sits in). Null when it
  /// is not drawn on its own: under a mask or a clip that cuts it, or not
  /// shown at all.
  (Matrix4, double, int)? _place(RenderPartMark mark) {
    final transform = Matrix4.identity();
    var alpha = 1.0;
    var depth = 0;
    RenderObject child = mark;
    while (child != this) {
      final parent = child.parent;
      if (parent == null) return null;
      switch (parent) {
        case RenderPartMark() when _roll.holds(parent):
          depth++;
        case RenderShaderMask():
        case RenderOffstage(offstage: true):
          return null;
        case RenderIndexedStack(:final index):
          var i = 0;
          for (
            var at = parent.firstChild;
            at != child;
            at = parent.childAfter(at!)
          ) {
            i++;
          }
          if (i != index) return null;
        case RenderOpacity(:final opacity):
          alpha *= opacity;
        case RenderAnimatedOpacity(:final opacity):
          alpha *= opacity.value;
      }
      final clip = parent.describeApproximatePaintClip(child);
      final step = Matrix4.identity();
      parent.applyPaintTransform(child, step);
      transform.setFrom(step.multiplied(transform));
      if (clip != null) {
        final rect = MatrixUtils.transformRect(
          transform,
          Offset.zero & mark.size,
        );
        final room = clip.inflate(0.5);
        if (!room.contains(rect.topLeft) || !room.contains(rect.bottomRight)) {
          return null;
        }
      }
      child = parent;
    }
    return (transform, alpha, depth);
  }

  PartLook _look(PartRun? run, double t, {required bool ground}) {
    if (run == null) return PartLook.up;
    final p = run.at(t);
    final beat = run.beat;
    final fold = beat.move == PartMove.fold && !ground;
    if (_leaving) {
      if (p >= 1) return PartLook.gone;
      if (p <= 0 || beat.move == PartMove.stay) return PartLook.up;
      final e = beat.curve.transform(p);
      return fold
          ? PartLook(height: 1 - e, moving: true)
          : PartLook(alpha: 1 - e, moving: true);
    }
    if (beat.move == PartMove.stay) return p > 0 ? PartLook.up : PartLook.gone;
    if (p <= 0) return PartLook.gone;
    if (p >= 1) return PartLook.up;
    final e = beat.curve.transform(p);
    return fold
        ? PartLook(height: e, moving: true)
        : PartLook(alpha: e, moving: true);
  }

  /// Paints again while a part moves, and when what is drawn changes. From
  /// the clock and from layout, never from paint.
  void _review() {
    if (!attached) return;
    if (!_active) {
      _apartNow(const {});
      if (_drawn != null) {
        _drawn = null;
        _dropLayers();
        markNeedsPaint();
      }
      return;
    }
    final now = _parts();
    _apartNow({for (final part in now.parts) part.mark});
    final moving = now.parts.any((part) => part.look.moving);
    if (moving || !_same(now, _drawn)) {
      _drawn = now;
      markNeedsPaint();
    }
  }

  void _apartNow(Set<RenderPartMark> apart) {
    for (final mark in {..._marksApart, ...apart}) {
      if (apart.contains(mark) != _marksApart.contains(mark) && mark.attached) {
        mark.markNeedsPaint();
      }
    }
    _marksApart = apart;
  }

  static bool _same(_Parts a, _Parts? b) {
    if (b == null || a.parts.length != b.parts.length) return false;
    for (var i = 0; i < a.parts.length; i++) {
      final (x, y) = (a.parts[i], b.parts[i]);
      if (x.mark != y.mark ||
          x.rect != y.rect ||
          x.alpha != y.alpha ||
          !_still(x.look, y.look)) {
        return false;
      }
    }
    return true;
  }

  static bool _still(PartLook a, PartLook b) =>
      a.height == b.height && a.alpha == b.alpha;

  /// How much a control at [rect] (in this box) is there to read and use
  /// now: as the innermost part that holds it all; held by none, the least
  /// of the parts it is on and of the ground.
  double inkOver(Rect rect) {
    if (!_active) return 1;
    final now = _parts();
    _Part? holder;
    var ink = now.ground.ink;
    for (final part in now.parts) {
      if (!part.rect.overlaps(rect)) continue;
      ink = math.min(ink, part.look.ink * part.alpha);
      final room = part.rect.inflate(0.5);
      if (room.contains(rect.topLeft) &&
          room.contains(rect.bottomRight) &&
          part.depth >= (holder?.depth ?? 0)) {
        holder = part;
      }
    }
    return holder == null ? ink : holder.look.ink * holder.alpha;
  }

  /// How the part at [point] (in this box) looks now, or the ground.
  PartLook lookAt(Offset point) {
    if (!_active) return PartLook.up;
    final now = _parts();
    for (final part in now.parts.reversed) {
      if (part.rect.contains(point)) return part.look;
    }
    return now.ground;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final drawn = _drawn;
    final child = this.child;
    if (drawn == null || child == null) {
      super.paint(context, offset);
      return;
    }
    context.paintChild(child, offset);
    final kept = <RenderPartMark>{};
    final deepest = drawn.parts.fold(
      0,
      (most, part) => math.max(most, part.depth),
    );
    for (var depth = 0; depth <= deepest; depth++) {
      for (final part in drawn.parts.where((part) => part.depth == depth)) {
        if (_paintPart(context, offset, part)) kept.add(part.mark);
      }
    }
    _layers.removeWhere((mark, handles) {
      if (kept.contains(mark)) return false;
      handles.$1.layer = null;
      handles.$2.layer = null;
      return true;
    });
  }

  /// One part's face, moved to where it is (toward its twin's place) and
  /// turned back on its bottom edge. False: nothing of it shows.
  bool _paintPart(PaintingContext context, Offset offset, _Part part) {
    final look = part.look;
    final alpha = look.alpha * part.alpha;
    final face = part.mark.child;
    if (!_placed(part.mark) ||
        alpha <= 0 ||
        look.height < 1e-3 ||
        face == null) {
      return false;
    }
    final size = part.mark.size;
    final transform = Matrix4.translationValues(offset.dx, offset.dy, 0);
    if (part.twin case (final place, final k)) {
      final to = Rect.lerp(part.rect, place, k)!;
      transform
        ..translateByDouble(to.left, to.top, 0, 1)
        ..scaleByDouble(
          to.width / part.rect.width,
          to.height / part.rect.height,
          1,
          1,
        )
        ..translateByDouble(-part.rect.left, -part.rect.top, 0, 1);
    }
    final turn = Matrix4.identity()
      ..setEntry(3, 2, 1 / Sizes.eye)
      ..rotateX(-look.tilt);
    transform
      ..multiply(part.transform)
      ..translateByDouble(size.width / 2, size.height, 0, 1)
      ..multiply(turn)
      ..translateByDouble(-size.width / 2, -size.height, 0, 1);
    final (moved, faded) = _layers.putIfAbsent(
      part.mark,
      () => (LayerHandle<TransformLayer>(), LayerHandle<OpacityLayer>()),
    );
    moved.layer = context.pushTransform(true, Offset.zero, transform, (
      context,
      offset,
    ) {
      if (alpha >= 1) {
        faded.layer = null;
        context.paintChild(face, offset);
      } else {
        faded.layer = context.pushOpacity(
          offset,
          (alpha * 255).round(),
          (context, offset) => context.paintChild(face, offset),
          oldLayer: faded.layer,
        );
      }
    }, oldLayer: moved.layer);
    return true;
  }
}
