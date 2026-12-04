import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../skin/skin.dart';
import 'part_mark.dart';
import 'phase_change.dart';

/// One screen in a change, its parts ([ChangePart]) moved by the change's
/// beats ([PhaseChange.runs]) and the rest, its ground, faded
/// ([PhaseChange.groundRun]). A part folds flat where it stands (its height
/// to nothing toward its own bottom edge), stands up there, or fades; the
/// ground fades. At rest, and in a change that names no parts, the screen
/// is painted as it is.
///
/// Nothing that moves is drawn again: a part's face is its own kept layer
/// and its back a kept picture of its outline in plain paper, both only
/// moved and scaled. Leaving, the face cuts to the back a quarter into the
/// fold; landing, the back stands and cuts to the face for the last quarter.
/// No one presses a control they have not seen: each part of the arriving
/// screen takes touches once it has landed, whole and at rest, even while
/// later parts still stand up; a touch on a part still moving is held here
/// and presses nothing under it (the switcher settles the change on it), so
/// the next touch presses.
class PartedScreen extends StatelessWidget {
  const PartedScreen({
    super.key,
    required this.change,
    required this.clock,
    required this.leaving,
    required this.live,
    required this.roll,
    this.after,
    required this.child,
  });

  final PhaseChange? change;
  final Animation<double> clock;
  final bool leaving;
  final bool live;

  /// Its parts, the same for as long as the screen is the same one.
  final PartRoll roll;

  /// Arriving: the leaving screen's parts. A part of this screen stands no
  /// earlier than the part of its name there has gone.
  final PartRoll? after;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return _Frame(
      roll: roll,
      after: after,
      change: change,
      clock: clock,
      leaving: leaving,
      back: (
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(skin.shape.radius),
        ),
        skin.parts.partBack,
        skin.parts.partBackEdge,
        skin.shape.edgeWidth,
      ),
      child: RepaintBoundary(
        child: ChangeScope(
          change: change,
          clock: clock,
          leaving: leaving,
          live: live,
          roll: roll,
          child: child,
        ),
      ),
    );
  }
}

/// A part's back: its outline when it names none, its paper, its edge line
/// and that line's width.
typedef PartBack = (ShapeBorder, Color, Color, double);

class _Frame extends SingleChildRenderObjectWidget {
  const _Frame({
    required this.roll,
    required this.after,
    required this.change,
    required this.clock,
    required this.leaving,
    required this.back,
    super.child,
  });

  final PartRoll roll;
  final PartRoll? after;
  final PhaseChange? change;
  final Animation<double> clock;
  final bool leaving;
  final PartBack back;

  @override
  RenderPartedScreen createRenderObject(BuildContext context) =>
      RenderPartedScreen._(roll)
        ..after = after
        ..change = change
        ..clock = clock
        ..leaving = leaving
        ..back = back;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderPartedScreen renderObject,
  ) => renderObject
    ..after = after
    ..change = change
    ..clock = clock
    ..leaving = leaving
    ..back = back;
}

/// How a part, or the ground, looks at a moment of its change.
class PartLook {
  const PartLook({
    this.height = 1,
    this.alpha = 1,
    this.face = true,
    this.moving = false,
  });

  static const up = PartLook();
  static const gone = PartLook(height: 0, alpha: 0);

  /// Its height as a share of its own, toward its bottom edge: 0 flat, 1
  /// standing (standing up passes 1 a little).
  final double height;
  final double alpha;

  /// Its face shows; else its paper back.
  final bool face;
  final bool moving;

  /// How much a control in it can be read and used: standing still, all.
  double get ink => face ? alpha * (1 - (height - 1).abs()).clamp(0, 1) : 0;
}

class _Part {
  const _Part(
    this.mark,
    this.transform,
    this.rect,
    this.alpha,
    this.look,
    this.live,
  );

  final RenderPartMark mark;
  final Matrix4 transform;
  final Rect rect;
  final double alpha;
  final PartLook look;
  final bool live;
}

class _Parts {
  const _Parts(this.parts, this.ground, this.groundLive);

  final List<_Part> parts;
  final PartLook ground;
  final bool groundLive;
}

/// The render side of [PartedScreen]: where the parts are, how each looks
/// now, which take touches. Tests and the act-time measure read [inkOver].
class RenderPartedScreen extends RenderProxyBox {
  RenderPartedScreen._(this._roll);

  final PartRoll _roll;

  PhaseChange? _change;
  set change(PhaseChange? change) {
    if (change == _change) return;
    _change = change;
    _seen.clear();
    _review();
  }

  PartRoll? _after;
  set after(PartRoll? after) {
    if (after == _after) return;
    _after = after;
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

  PartBack? _back;
  set back(PartBack back) {
    if (back == _back) return;
    _back = back;
    markNeedsPaint();
  }

  /// What was drawn at the last review: painted again when it changes.
  _Parts? _drawn;
  final _layers =
      <
        RenderPartMark,
        (LayerHandle<TransformLayer>, LayerHandle<OpacityLayer>)
      >{};
  final _groundLayer = LayerHandle<OpacityLayer>();

  bool get _active => _change?.parted ?? false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _clock.addListener(_review);
  }

  @override
  void detach() {
    _clock.removeListener(_review);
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
    _groundLayer.layer = null;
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
      return const _Parts([], PartLook.up, true);
    }
    final placed = <(RenderPartMark, Matrix4, Rect, double)>[];
    for (final mark in _roll.marks) {
      if (!mark.attached || !mark.hasSize || mark.child == null) continue;
      if (_place(mark) case (final transform, final alpha)) {
        final rect = MatrixUtils.transformRect(
          transform,
          Offset.zero & mark.size,
        );
        placed.add((mark, transform, rect, alpha));
      }
    }
    placed.sort((a, b) {
      final top = a.$3.top.compareTo(b.$3.top);
      return top != 0 ? top : a.$3.left.compareTo(b.$3.left);
    });
    final groups = <(Object, double)>[];
    final groupOf = <int>[];
    for (final (mark, _, rect, _) in placed) {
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
            : run.from(
                math.max(
                  _after?.gone[groups[i].$1] ?? 0,
                  _seen.putIfAbsent(groups[i].$1, () => forward ? t : 0),
                ),
              ),
    ];
    if (_leaving) {
      _roll.gone.clear();
      for (final (i, run) in runs.indexed) {
        if (run == null) continue;
        final name = groups[i].$1;
        _roll.gone[name] = math.max(_roll.gone[name] ?? 0, run.end);
      }
    }
    final groundRun =
        change.groundRun(leaving: _leaving) ??
        (groups.isEmpty
            ? change.runs(const [null], leaving: _leaving).single
            : null);
    return _Parts(
      [
        for (final (i, (mark, transform, rect, alpha)) in placed.indexed)
          _Part(
            mark,
            transform,
            rect,
            alpha,
            _look(runs[groupOf[i]], t, ground: false),
            _live(runs[groupOf[i]], t),
          ),
      ],
      _look(groundRun, t, ground: true),
      _live(groundRun, t),
    );
  }

  bool _live(PartRun? run, double t) => switch (run) {
    null => true,
    final run => _leaving ? t < run.end : t >= run.end,
  };

  /// How [mark] is drawn from this box: the transform to its place and the
  /// share of ink what it sits in leaves it. Null when it is not drawn on
  /// its own: under another part, a mask, or a clip that cuts it, or not
  /// shown at all.
  (Matrix4, double)? _place(RenderPartMark mark) {
    final transform = Matrix4.identity();
    var alpha = 1.0;
    RenderObject child = mark;
    while (child != this) {
      final parent = child.parent;
      if (parent == null) return null;
      switch (parent) {
        case RenderPartMark() when _roll.holds(parent):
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
    return (transform, alpha);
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
          ? PartLook(height: 1 - e, face: p < _cut, moving: true)
          : PartLook(alpha: 1 - e, moving: true);
    }
    if (beat.move == PartMove.stay) return p > 0 ? PartLook.up : PartLook.gone;
    if (p <= 0) return PartLook.gone;
    if (p >= 1) return PartLook.up;
    final e = beat.curve.transform(p);
    return fold
        ? PartLook(height: e, face: p >= 1 - _cut, moving: true)
        : PartLook(alpha: e, moving: true);
  }

  /// The share of a fold its face shows, leaving (the first) and landing
  /// (the last): the rest of it is its back.
  static const _cut = 0.25;

  /// Paints again while a part moves, and when what is drawn changes. From
  /// the clock and from layout, never from paint.
  void _review() {
    if (!attached) return;
    if (!_active) {
      for (final mark in _roll.marks) {
        mark.apart = false;
      }
      if (_drawn != null) {
        _drawn = null;
        _dropLayers();
        markNeedsPaint();
      }
      return;
    }
    final now = _parts();
    final apart = {for (final part in now.parts) part.mark};
    for (final mark in _roll.marks) {
      mark.apart = apart.contains(mark);
    }
    final moving =
        now.ground.moving || now.parts.any((part) => part.look.moving);
    if (moving || !_same(now, _drawn)) {
      _drawn = now;
      markNeedsPaint();
    }
  }

  static bool _same(_Parts a, _Parts? b) {
    if (b == null || a.parts.length != b.parts.length) return false;
    if (!_still(a.ground, b.ground)) return false;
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
      a.height == b.height && a.alpha == b.alpha && a.face == b.face;

  /// How much a control at [rect] (in this box) is there to read and use
  /// now: the least of the parts it is on, and of the ground unless one
  /// part holds it all.
  double inkOver(Rect rect) {
    if (!_active) return 1;
    final now = _parts();
    var ink = 1.0;
    var held = false;
    for (final part in now.parts) {
      if (!part.rect.overlaps(rect)) continue;
      ink = math.min(ink, part.look.ink * part.alpha);
      held =
          held ||
          part.rect.inflate(0.5).contains(rect.topLeft) &&
              part.rect.inflate(0.5).contains(rect.bottomRight);
    }
    return held ? ink : math.min(ink, now.ground.ink);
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
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (_active) {
      final now = _parts();
      final part = now.parts.reversed
          .where((part) => part.rect.contains(position))
          .firstOrNull;
      if (!(part?.live ?? now.groundLive)) return size.contains(position);
    }
    return super.hitTest(result, position: position);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final drawn = _drawn;
    final child = this.child;
    if (drawn == null || child == null) {
      super.paint(context, offset);
      return;
    }
    final ground = drawn.ground.alpha;
    if (ground >= 1) {
      _groundLayer.layer = null;
      context.paintChild(child, offset);
    } else if (ground > 0) {
      _groundLayer.layer = context.pushOpacity(
        offset,
        (ground * 255).round(),
        (context, offset) => context.paintChild(child, offset),
        oldLayer: _groundLayer.layer,
      );
    } else {
      _groundLayer.layer = null;
    }
    final kept = <RenderPartMark>{};
    for (final part in drawn.parts) {
      if (_paintPart(context, offset, part)) kept.add(part.mark);
    }
    _layers.removeWhere((mark, handles) {
      if (kept.contains(mark)) return false;
      handles.$1.layer = null;
      handles.$2.layer = null;
      return true;
    });
  }

  /// One part, its face or its back, moved to where it is and scaled to
  /// its height toward its bottom edge. False: nothing of it shows.
  bool _paintPart(PaintingContext context, Offset offset, _Part part) {
    final look = part.look;
    final alpha = look.alpha * part.alpha;
    final back = _back;
    final face = part.mark.child;
    if (alpha <= 0 || look.height < 1e-3 || back == null || face == null) {
      return false;
    }
    final bottom = part.mark.size.height;
    final transform = Matrix4.translationValues(offset.dx, offset.dy, 0)
      ..multiply(part.transform)
      ..multiply(Matrix4.translationValues(0, bottom, 0))
      ..multiply(Matrix4.diagonal3Values(1, look.height, 1))
      ..multiply(Matrix4.translationValues(0, -bottom, 0));
    final (moved, faded) = _layers.putIfAbsent(
      part.mark,
      () => (LayerHandle<TransformLayer>(), LayerHandle<OpacityLayer>()),
    );
    void draw(PaintingContext context, Offset offset) {
      if (look.face) {
        context.paintChild(face, offset);
      } else {
        context.addLayer(part.mark.back(back.$1, back.$2, back.$3, back.$4));
      }
    }

    moved.layer = context.pushTransform(true, Offset.zero, transform, (
      context,
      offset,
    ) {
      if (alpha >= 1) {
        faded.layer = null;
        draw(context, offset);
      } else {
        faded.layer = context.pushOpacity(
          offset,
          (alpha * 255).round(),
          draw,
          oldLayer: faded.layer,
        );
      }
    }, oldLayer: moved.layer);
    return true;
  }
}
