import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../skin/skin.dart';
import 'phase_change.dart';

/// The parts one screen marks (`ChangePart`), told to its [ChangeBands].
class PartRoll {
  final _marks = <RenderPartMark>{};
}

/// Where a `ChangePart` stands: the top of its band.
class RenderPartMark extends RenderProxyBox {
  RenderPartMark(this.name, this._roll);

  Object name;
  PartRoll? _roll;

  set roll(PartRoll? roll) {
    if (roll == _roll) return;
    if (attached) _roll?._marks.remove(this);
    _roll = roll;
    if (attached) _roll?._marks.add(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _roll?._marks.add(this);
  }

  @override
  void detach() {
    _roll?._marks.remove(this);
    super.detach();
  }
}

/// One screen in a change, cut in bands at the parts it marks and moved by
/// the change's beats ([PhaseChange.runs]): a band folds down flat where it
/// stands (about its bottom edge, in perspective), stands up where it will
/// sit, or fades. At rest, and in a change that names no parts, the screen is
/// painted as it is.
///
/// A folding band turns as its plain paper back, a flat rectangle, so no
/// picture of the screen is ever taken: leaving, the back covers its face in
/// the first half (it does not turn there) and then folds away; landing, the
/// back stands up and the face inks in under it, upright, over the last 60%.
/// The faces paint live, clipped to the bands that show them; no filter, and
/// no layer but a band that fades.
/// No one presses a control they have not seen: the arriving screen takes
/// touches once every band has landed, whole and at rest; a touch before
/// that is held here and presses nothing under it (the switcher settles the
/// change on it), so the next touch presses.
class ChangeBands extends StatefulWidget {
  const ChangeBands({
    super.key,
    required this.change,
    required this.clock,
    required this.leaving,
    required this.live,
    required this.child,
  });

  final PhaseChange? change;
  final Animation<double> clock;
  final bool leaving;
  final bool live;
  final Widget child;

  @override
  State<ChangeBands> createState() => _ChangeBandsState();
}

class _ChangeBandsState extends State<ChangeBands> {
  final _roll = PartRoll();

  @override
  Widget build(BuildContext context) => _Frame(
    roll: _roll,
    change: widget.change,
    clock: widget.clock,
    leaving: widget.leaving,
    back: context.skin.night.panel,
    child: ChangeScope(
      change: widget.change,
      clock: widget.clock,
      leaving: widget.leaving,
      live: widget.live,
      roll: _roll,
      child: widget.child,
    ),
  );
}

class _Frame extends SingleChildRenderObjectWidget {
  const _Frame({
    required this.roll,
    required this.change,
    required this.clock,
    required this.leaving,
    required this.back,
    super.child,
  });

  final PartRoll roll;
  final PhaseChange? change;
  final Animation<double> clock;
  final bool leaving;
  final Color back;

  @override
  RenderChangeBands createRenderObject(BuildContext context) =>
      RenderChangeBands._(roll)
        ..change = change
        ..clock = clock
        ..leaving = leaving
        ..back = back;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderChangeBands renderObject,
  ) => renderObject
    ..change = change
    ..clock = clock
    ..leaving = leaving
    ..back = back;
}

/// How a band looks at a moment of its change.
class BandLook {
  const BandLook({
    required this.shown,
    this.turn = 0,
    this.alpha = 1,
    this.shade = 0,
    this.moving = false,
  });

  static const up = BandLook(shown: 1);
  static const gone = BandLook(shown: 0, alpha: 0);

  /// How much of it is there: 0 gone, 1 standing (a fold may pass 1).
  final double shown;

  /// How far it leans toward the eye, as a share of lying flat.
  final double turn;
  final double alpha;

  /// How much of its face is covered by its plain paper back: at 1 there
  /// is no face, only the back.
  final double shade;
  final bool moving;

  bool get face => shade < 1;

  /// How much a control in it can be read and used: standing still, all.
  double get ink => face && turn == 0 ? alpha * (1 - shade) : 0;
}

class _Band {
  const _Band(this.top, this.bottom, this.look, this.live);

  final double top;
  final double bottom;
  final BandLook look;
  final bool live;
}

/// The render side of [ChangeBands]: where the bands are, how each looks
/// now, which take touches. Tests and the act-time measure read [inkOver].
class RenderChangeBands extends RenderProxyBox {
  RenderChangeBands._(this._roll);

  final PartRoll _roll;

  PhaseChange? _change;
  set change(PhaseChange? change) {
    if (change == _change) return;
    _change = change;
    _review();
  }

  Animation<double> _clock = kAlwaysCompleteAnimation;
  set clock(Animation<double> clock) {
    if (clock == _clock) return;
    if (attached) _clock.removeListener(_review);
    _clock = clock;
    if (attached) _clock.addListener(_review);
    _review();
  }

  bool _leaving = false;
  set leaving(bool leaving) {
    if (leaving == _leaving) return;
    _leaving = leaving;
    _review();
  }

  Color _back = const Color(0xFF000000);
  set back(Color back) {
    if (back == _back) return;
    _back = back;
    markNeedsPaint();
  }

  /// What the bands looked like at the last review: painted again when it
  /// changes.
  List<(double, double, BandLook)>? _drawn;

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
  void performLayout() {
    super.performLayout();
    _review();
  }

  /// The screen's bands, top down, and how each is now.
  List<_Band> _bands() {
    final change = _change;
    if (change == null || !hasSize) return const [];
    final tops = <(double, Object)>[];
    for (final mark in _roll._marks) {
      if (!mark.attached || !mark.hasSize) continue;
      final top = _topOf(mark);
      if (top == null) continue;
      tops.add((top.clamp(0, size.height).toDouble(), mark.name));
    }
    tops.sort((a, b) => a.$1.compareTo(b.$1));
    final names = tops.isEmpty
        ? const <Object?>[null]
        : [for (final t in tops) t.$2];
    final runs = change.runs(names, leaving: _leaving);
    final t = _clock.value;
    final landed = runs.every((run) => run == null || t >= run.end);
    return [
      for (var i = 0; i < names.length; i++)
        _Band(
          i == 0 ? 0 : tops[i].$1,
          i + 1 < tops.length ? tops[i + 1].$1 : size.height,
          _look(runs[i], t),
          switch (runs[i]) {
            null => _leaving || landed,
            final run => _leaving ? t < run.end : landed,
          },
        ),
    ];
  }

  /// Where [mark] stands in this box: the offsets it is laid out at, read in
  /// layout (no paint transform: a part's lean or lift is not where it
  /// stands, and a transform's size is not ours to read here). Null when it
  /// is not under this box.
  double? _topOf(RenderPartMark mark) {
    var top = 0.0;
    RenderObject child = mark;
    while (child != this) {
      final parent = child.parent;
      if (parent == null) return null;
      final data = child.parentData;
      if (data is BoxParentData) {
        top += data.offset.dy;
      } else if (data is SliverPhysicalParentData) {
        top += data.paintOffset.dy;
      } else if (parent is! RenderBox) {
        final transform = Matrix4.identity();
        parent.applyPaintTransform(child, transform);
        top += transform.getTranslation().y;
      }
      child = parent;
    }
    return top;
  }

  BandLook _look(BandRun? run, double t) {
    if (run == null) return BandLook.up;
    final p = run.at(t);
    final beat = run.beat;
    if (_leaving) {
      if (p >= 1) return BandLook.gone;
      if (p <= 0 || beat.move == PartMove.stay) return BandLook.up;
      final e = beat.curve.transform(p);
      return switch (beat.move) {
        PartMove.fold when p < _inkOut => BandLook(
          shown: 1 - e,
          shade: p / _inkOut,
          moving: true,
        ),
        PartMove.fold => BandLook(
          shown: 1 - e,
          turn: e,
          shade: 1,
          moving: true,
        ),
        _ => BandLook(shown: 1 - e, alpha: 1 - e, moving: true),
      };
    }
    if (beat.move == PartMove.stay) return p > 0 ? BandLook.up : BandLook.gone;
    if (p <= 0) return BandLook.gone;
    if (p >= 1) return BandLook.up;
    final e = beat.curve.transform(p);
    return switch (beat.move) {
      PartMove.fold when p > 1 - _inkIn => BandLook(
        shown: e,
        shade: (1 - p) / _inkIn,
        moving: true,
      ),
      PartMove.fold => BandLook(shown: e, turn: 1 - e, shade: 1, moving: true),
      _ => BandLook(shown: e, alpha: e, moving: true),
    };
  }

  /// The share of a fold its face takes to ink out, leaving (it has turned
  /// an eighth of the way by then), and to ink in, landing (nearly upright).
  static const _inkOut = 0.5;
  static const _inkIn = 0.6;

  /// Paints again while a band moves, and when what is drawn changes. From
  /// the clock and from layout, never from paint.
  void _review() {
    if (!attached) return;
    if (!_active) {
      if (_drawn != null) {
        _drawn = null;
        markNeedsPaint();
      }
      return;
    }
    final bands = _bands();
    final moving = bands.any((band) => band.look.moving);
    final drawn = [
      for (final band in bands)
        (band.top, band.bottom, band.look.moving ? band.look : _still(band)),
    ];
    if (moving || !_same(drawn, _drawn)) {
      _drawn = drawn;
      markNeedsPaint();
    }
  }

  static BandLook _still(_Band band) =>
      band.look.alpha > 0 ? BandLook.up : BandLook.gone;

  static bool _same(
    List<(double, double, BandLook)> a,
    List<(double, double, BandLook)>? b,
  ) {
    if (b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].$1 != b[i].$1 ||
          a[i].$2 != b[i].$2 ||
          a[i].$3.alpha != b[i].$3.alpha) {
        return false;
      }
    }
    return true;
  }

  /// How much a control at [rect] (in this box) is there to read and use
  /// now: the least of the bands it is on.
  double inkOver(Rect rect) {
    if (!_active) return 1;
    var ink = 1.0;
    for (final band in _bands()) {
      if (band.bottom <= rect.top || band.top >= rect.bottom) continue;
      ink = math.min(ink, band.look.ink);
    }
    return ink;
  }

  /// How the band at [y] (in this box) looks now.
  BandLook lookAt(double y) {
    if (!_active) return BandLook.up;
    for (final band in _bands()) {
      if (y >= band.top && y < band.bottom) return band.look;
    }
    return BandLook.up;
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (_active) {
      for (final band in _bands()) {
        if (position.dy >= band.top && position.dy < band.bottom) {
          if (!band.live) return size.contains(position);
          break;
        }
      }
    }
    return super.hitTest(result, position: position);
  }

  /// The depth of the perspective, as a share of the screen's height (the
  /// mock's 1100 over 844): never nearer than the tallest band.
  static const _depth = 1.3;

  @override
  void paint(PaintingContext context, Offset offset) {
    final drawn = _drawn;
    final child = this.child;
    if (drawn == null || child == null) {
      super.paint(context, offset);
      return;
    }
    void face(PaintingContext context, Offset offset) =>
        context.paintChild(child, offset);
    final runs = <Rect>[];
    double? from;
    var to = 0.0;
    void flush() {
      final top = from;
      if (top == null) return;
      from = null;
      runs.add(Rect.fromLTRB(0, top, size.width, to));
    }

    for (final (top, bottom, look) in drawn) {
      if (!look.face || look.alpha <= 0) {
        flush();
      } else if (look.alpha >= 1) {
        from ??= top;
        to = bottom;
      } else {
        flush();
        context.pushOpacity(
          offset,
          (look.alpha * 255).round(),
          (context, offset) => context.pushClipRect(
            needsCompositing,
            offset,
            Rect.fromLTRB(0, top, size.width, bottom),
            face,
          ),
        );
      }
    }
    flush();
    _paintFaces(context, offset, runs, face);
    _paintBacks(context.canvas, offset, drawn);
  }

  /// The screen painted once, clipped to the bands that show their faces: a
  /// part's own layer can sit in one place only.
  void _paintFaces(
    PaintingContext context,
    Offset offset,
    List<Rect> runs,
    PaintingContextCallback face,
  ) {
    if (runs.isEmpty) return;
    if (runs.length == 1) {
      final run = runs.single;
      if (run.top <= 0 && run.bottom >= size.height) {
        face(context, offset);
      } else {
        context.pushClipRect(needsCompositing, offset, run, face);
      }
      return;
    }
    context.pushClipPath(
      needsCompositing,
      offset,
      Offset.zero & size,
      runs.fold(Path(), (path, run) => path..addRect(run)),
      face,
    );
  }

  /// Each band's paper back: over its face as it inks, or turning alone.
  void _paintBacks(
    Canvas canvas,
    Offset offset,
    List<(double, double, BandLook)> drawn,
  ) {
    final paint = Paint();
    final depth = size.height * _depth;
    final centre = size.center(Offset.zero);
    for (final (top, bottom, look) in drawn) {
      if (look.shade <= 0 || look.alpha <= 0 || bottom <= top) continue;
      paint.color = _back.withValues(alpha: look.shade * look.alpha);
      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      if (look.turn != 0) {
        final pivot = Offset(centre.dx, bottom);
        canvas.transform(
          (Matrix4.translationValues(centre.dx, centre.dy, 0)
                ..multiply(Matrix4.identity()..setEntry(3, 2, 1 / depth))
                ..multiply(
                  Matrix4.translationValues(
                    pivot.dx - centre.dx,
                    pivot.dy - centre.dy,
                    0,
                  ),
                )
                ..rotateX(look.turn * math.pi / 2)
                ..multiply(Matrix4.translationValues(-pivot.dx, -pivot.dy, 0)))
              .storage,
        );
      }
      canvas.drawRect(Rect.fromLTRB(0, top, size.width, bottom), paint);
      canvas.restore();
    }
  }
}
