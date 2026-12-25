import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import 'part_mark.dart';
import 'phase_change.dart';

part 'parted_screen_parts.dart';

/// One screen in a change, its parts ([ChangePart]) moved by the change's
/// beats ([PhaseChange.runs]). A part folds flat where it stands, turning
/// back on its bottom edge as a hinge, its far edge drawn smaller
/// ([Sizes.eye]); stands up there; or fades. The ground fades in its own
/// paint (`ChangeScope.ground`). At rest, in a change that names no parts,
/// and while every part stands where it rests, the screen is painted as it
/// is.
///
/// Nothing that moves is drawn again: a part's face is its own kept layer,
/// only moved and turned, its face shown the whole way. A part whose beat
/// [Beat.reshape]s and its twin on the other screen ([pair]) are drawn in
/// one outline, from the leaving one's to the arriving one's, the arriving
/// one fading in over the leaving one, which is gone once it is there. A
/// touch lands where things rest. A part can be new as it paints: its data
/// landed since the clock's last tick, in a box laid out on its own.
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

/// The render side of [PartedScreen]: where the parts are, how each looks
/// now. Tests and the act-time measure read [inkOver].
class RenderPartedScreen extends RenderProxyBox {
  RenderPartedScreen._(this._roll) {
    _roll.apart = _apart;
  }

  final PartRoll _roll;

  /// How many times a part's place was looked up, through everything it sits
  /// in, on any screen: what a tick of a change costs before it paints.
  @visibleForTesting
  static int debugPlaced = 0;

  PhaseChange? _change;
  set change(PhaseChange? change) {
    if (change == _change) return;
    _change = change;
    _seen.clear();
    _review();
  }

  /// Arriving: where the change's clock was, going forward, when each part
  /// was first laid out in it. A part stands no earlier: one that comes
  /// with its data (after a hold) stands from there, never in whole; and a
  /// part in it comes as much later as it does.
  final _seen = <Object, double>{};

  /// Arriving: the parts laid out by the start of their stretch.
  var _onTime = <Object>{};

  Animation<double> _clock = kAlwaysCompleteAnimation;
  set clock(Animation<double> clock) {
    if (clock == _clock) return;
    if (attached) _clock.removeListener(_tick);
    _clock = clock;
    _seen.clear();
    if (attached) _clock.addListener(_tick);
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

  /// The parts as looked up for a new mark's paint, once a review.
  _Parts? _painted;

  /// The marks drawn apart at the last review.
  var _marksApart = <RenderPartMark>{};

  /// Asked as [mark] paints. One new since the last review is looked up now:
  /// moving, [paint] draws it where it is; gone, it is left out.
  bool _apart(RenderPartMark mark) {
    if (!_placed(mark)) return false;
    if (_marksApart.contains(mark)) return true;
    if (!_active || (_drawn?.parts.any((part) => part.mark == mark) ?? false)) {
      return false;
    }
    final now = (_painted ??= _parts()).parts
        .where((part) => part.mark == mark)
        .firstOrNull;
    if (now == null || now.rests) return false;
    _marksApart = {..._marksApart, mark};
    return true;
  }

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
    _clock.addListener(_tick);
    _pair?._screens.add(this);
  }

  @override
  void detach() {
    _clock.removeListener(_tick);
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
      return const _Parts([], PartLook.up, 0, 0, all: true);
    }
    final placed = <(RenderPartMark, Matrix4, Rect, double, int)>[];
    final holders = <RenderPartMark, RenderPartMark>{};
    var onPaper = 0;
    for (final mark in _roll.marks) {
      if (!_placed(mark)) continue;
      if (_place(mark) case (
        final transform,
        final alpha,
        final depth,
        final holder,
      )) {
        if (holder != null && change.onPaper(mark.name, leaving: _leaving)) {
          onPaper++;
          continue;
        }
        final rect = MatrixUtils.transformRect(
          transform,
          Offset.zero & mark.size,
        );
        placed.add((mark, transform, rect, alpha, depth));
        if (holder != null) holders[mark] = holder;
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
    final declared = change.runs([
      for (final group in groups) group.$1,
    ], leaving: _leaving);
    final runs = [
      for (final (i, run) in declared.indexed)
        _leaving || run == null
            ? run
            : run.from(_seen.putIfAbsent(groups[i].$1, () => forward ? t : 0)),
    ];
    if (!_leaving) {
      final groupOfMark = {
        for (final (i, part) in placed.indexed) part.$1: groupOf[i],
      };
      for (final (i, part) in placed.indexed) {
        final own = declared[groupOf[i]];
        final held = groupOfMark[holders[part.$1]];
        if (own == null || held == null) continue;
        if ((runs[held], declared[held]) case (final by?, final was?)) {
          runs[groupOf[i]] = runs[groupOf[i]]!.from(
            own.start + by.start - was.start,
          );
        }
      }
      _onTime = {
        for (final (i, run) in runs.indexed)
          if (run != null && identical(run, declared[i])) groups[i].$1,
      };
    }
    final groundRun =
        change.groundRun(leaving: _leaving) ??
        (groups.isEmpty
            ? change.runs(const [null], leaving: _leaving).single
            : null);
    // Until the next part, or the ground, begins.
    final next = [
      for (final run in [...runs, groundRun])
        if (run != null && run.at(t) <= 0) run.start,
    ].fold(double.infinity, math.min);
    return _Parts(
      [
        for (final (i, (mark, transform, rect, alpha, depth)) in placed.indexed)
          if (_twin(mark, runs[groupOf[i]], t, change) case final twin?)
            _Part(
              mark,
              transform,
              rect,
              alpha,
              depth,
              _leaving
                  ? (twin.$2 < 1 ? const PartLook(moving: true) : PartLook.gone)
                  : _look(runs[groupOf[i]], t, ground: false),
              twin,
            )
          else
            _Part(
              mark,
              transform,
              rect,
              alpha,
              depth,
              _look(runs[groupOf[i]], t, ground: false),
              null,
            ),
      ],
      _look(groundRun, t, ground: true),
      t,
      next,
      all: placed.length + onPaper == _roll.marks.length,
    );
  }

  /// A part that reshapes: its twin's place and how far toward it it is
  /// drawn, going from the leaving one's outline to the arriving one's over
  /// [Motion.reshape] from the start of its run, on [Motion.climb]. Null: it
  /// has no twin, or it arrives later than its start.
  (Rect, double)? _twin(
    RenderPartMark mark,
    PartRun? run,
    double t,
    PhaseChange change,
  ) {
    if (run == null || !run.beat.reshape) return null;
    if (!_leaving && !_onTime.contains(mark.name)) return null;
    final place = _pair?.twin(this, mark.name);
    if (place == null) return null;
    final whole = change.length.inMicroseconds;
    final span = Motion.reshape.inMicroseconds / whole;
    final k = span <= 0 ? 1.0 : ((t - run.start) / span).clamp(0.0, 1.0);
    final e = Motion.climb.transform(k);
    return (place, _leaving ? e : 1 - e);
  }

  /// How [mark] is drawn from this box: the transform to its place, the
  /// share of ink what it sits in leaves it, how many parts it sits in
  /// (each moves on its own, drawn over the part it sits in) and the
  /// innermost of them. Null when it is not drawn on its own: under a mask
  /// or a clip that cuts it, or not shown at all.
  (Matrix4, double, int, RenderPartMark?)? _place(RenderPartMark mark) {
    assert(() {
      debugPlaced++;
      return true;
    }());
    final transform = Matrix4.identity();
    var alpha = 1.0;
    var depth = 0;
    RenderPartMark? holder;
    RenderObject child = mark;
    while (child != this) {
      final parent = child.parent;
      if (parent == null) return null;
      switch (parent) {
        case RenderPartMark() when _roll.holds(parent):
          depth++;
          holder ??= parent;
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
    return (transform, alpha, depth, holder);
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

  void _tick() {
    _painted = null;
    if (!_stands) _review();
  }

  /// The clock going on alone changes nothing of what the last review found:
  /// no part moves, came or went since, none begins before now, and those
  /// that show are where they were. Saves the way up from every part folded
  /// away or still to come, at each tick of a change.
  bool get _stands {
    final drawn = _drawn;
    if (!attached ||
        drawn == null ||
        _reviewed != _roll.changes ||
        _clock.status != AnimationStatus.forward ||
        !drawn.stillAt(_clock.value)) {
      return false;
    }
    return drawn.parts
        .where((part) => part.look.alpha > 0 && _marksApart.contains(part.mark))
        .every((part) {
          if (!_placed(part.mark)) return false;
          final at = _place(part.mark);
          return at != null && at.$1 == part.transform && at.$2 == part.alpha;
        });
  }

  /// The roll's changes at the last review; -1: it had a part it could not
  /// place, which may be there at any tick.
  var _reviewed = -1;

  /// Paints again while a part moves, and when what is drawn changes. From
  /// the clock and from layout, never from paint.
  void _review() {
    _painted = null;
    _reviewed = -1;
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
    _apartNow(
      now.parts.every((part) => part.rests)
          ? const {}
          : {for (final part in now.parts) part.mark},
    );
    final moving = now.parts.any((part) => part.look.moving);
    if (moving || !now.looksAs(_drawn)) markNeedsPaint();
    _drawn = now;
    if (now.all) _reviewed = _roll.changes;
  }

  void _apartNow(Set<RenderPartMark> apart) {
    for (final mark in {..._marksApart, ...apart}) {
      if (apart.contains(mark) != _marksApart.contains(mark) && mark.attached) {
        mark.markNeedsPaint();
      }
    }
    _marksApart = apart;
  }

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

  /// What was drawn at the last paint, part by part: its name, its
  /// outline (on its way to its twin's) and its ink.
  @visibleForTesting
  List<(Object, Rect, double)> get drawnParts => [
    for (final part in _drawn?.parts ?? const <_Part>[])
      if (_placed(part.mark) &&
          part.look.alpha * part.alpha > 0 &&
          part.look.height >= 1e-3)
        (
          part.mark.name,
          switch (part.twin) {
            (final place, final k) => Rect.lerp(part.rect, place, k)!,
            null => part.rect,
          },
          part.look.alpha * part.alpha,
        ),
  ];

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
    // With what [_apart] found new as the screen painted.
    final now = _painted ?? drawn;
    final kept = <RenderPartMark>{};
    final deepest = now.parts.fold(
      0,
      (most, part) => math.max(most, part.depth),
    );
    for (var depth = 0; depth <= deepest; depth++) {
      for (final part in now.parts.where(
        (part) => part.depth == depth && _marksApart.contains(part.mark),
      )) {
        if (_paintPart(context, offset, part, _layers)) kept.add(part.mark);
      }
    }
    _layers.removeWhere((mark, handles) {
      if (kept.contains(mark)) return false;
      handles.$1.layer = null;
      handles.$2.layer = null;
      return true;
    });
  }
}
