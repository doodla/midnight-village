import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../layout/space.dart';

/// The ground on which [Glide]s move: when a change on it gives them other
/// places, all of them go there together, in one [Motion.settle], from where
/// they are drawn. Inside the page's scroll, so a scroll is no move.
///
/// Only what the table does moves them: with reduced motion, another width or
/// another text size they stand in their new places at once.
class GlideGround extends StatefulWidget {
  const GlideGround({super.key, required this.child});

  final Widget child;

  @override
  State<GlideGround> createState() => _GlideGroundState();
}

class _GlideGroundState extends State<GlideGround>
    with SingleTickerProviderStateMixin {
  late final _places = _Places(
    AnimationController(vsync: this, duration: Motion.settle),
  );

  @override
  void dispose() {
    _places.time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _GlideScope(
    places: _places,
    child: _GroundBox(
      places: _places,
      still: MediaQuery.disableAnimationsOf(context),
      text: MediaQuery.textScalerOf(context),
      child: widget.child,
    ),
  );
}

/// One thing that moves as a whole to its new place on the [GlideGround]
/// around it, known by its [id] whatever row it is in: drawn on its way, at one
/// even size from the old place's to the new one's, never laid out again. A
/// finger meets it where it is drawn. With no ground it just stands; new on the
/// ground it stands too, and shows only as the one under it makes the room.
class Glide extends SingleChildRenderObjectWidget {
  Glide({required this.id, required Widget child})
    : super(
        key: ValueKey(id),
        child: RepaintBoundary(child: child),
      );

  final Object id;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlide(id, _GlideScope.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderGlide)
        ..id = id
        ..places = _GlideScope.of(context);
}

class _GlideScope extends InheritedWidget {
  const _GlideScope({required this.places, required super.child});

  final _Places places;

  static _Places? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GlideScope>()?.places;

  @override
  bool updateShouldNotify(_GlideScope old) => old.places != places;
}

/// Where each thing on a ground stands, and where it set out from.
class _Places {
  _Places(this.time) {
    time.addListener(_drawAgain);
  }

  final AnimationController time;
  final glides = <_RenderGlide>{};
  var _stands = <Object, Rect>{};
  var _from = <Object, Rect>{};
  var _new = <Object>{};

  void _drawAgain() {
    for (final glide in glides) {
      glide.markNeedsPaint();
    }
  }

  Rect? drawn(Object id) {
    final to = _stands[id], from = _from[id];
    if (to == null || from == null || !time.isAnimating) return to;
    return Rect.lerp(from, to, Motion.curve.transform(time.value));
  }

  /// How much of the height of a thing just come there is room for by now: its
  /// foot keeps from the next one under it as far as when all stand. Null: all.
  double? room(Object id) {
    final at = _stands[id];
    if (at == null || !time.isAnimating || !_new.contains(id)) return null;
    double? room;
    for (final MapEntry(key: under, value: to) in _stands.entries) {
      if (to.top < at.bottom || _new.contains(under)) continue;
      final now = at.height - (to.top - drawn(under)!.top);
      if (room == null || now < room) room = now;
    }
    return room == null || room >= at.height ? null : math.max(0, room);
  }

  /// The ground was laid out: each thing now stands at [stands].
  void laidOut(Map<Object, Rect> stands, {required bool still}) {
    if (still) {
      _stands = stands;
      _from = {};
      time.stop();
      _drawAgain();
      return;
    }
    final moved = stands.entries.any(
      (e) => _stands[e.key] != null && !_near(_stands[e.key]!, e.value),
    );
    if (moved) {
      _new = {
        for (final id in stands.keys)
          if (_stands[id] == null || (time.isAnimating && _new.contains(id)))
            id,
      };
      _from = {for (final id in stands.keys) id: ?drawn(id)};
    }
    _stands = stands;
    if (moved) time.forward(from: 0);
  }

  static bool _near(Rect a, Rect b) =>
      (a.topLeft - b.topLeft).distance < 0.5 && (a.width - b.width).abs() < 0.5;
}

class _GroundBox extends SingleChildRenderObjectWidget {
  const _GroundBox({
    required this.places,
    required this.still,
    required this.text,
    required super.child,
  });

  final _Places places;
  final bool still;
  final TextScaler text;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGround(places, still, text);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderGround)
        ..still = still
        ..text = text;
}

class _RenderGround extends RenderProxyBox {
  _RenderGround(this.places, this.still, this._text);

  final _Places places;
  bool still;
  TextScaler _text;
  double? _width;
  var _asNew = true;

  set text(TextScaler text) {
    if (text == _text) return;
    _text = text;
    _asNew = true;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    super.performLayout();
    final cut = still || _asNew || _width != constraints.maxWidth;
    _asNew = false;
    _width = constraints.maxWidth;
    places.laidOut({
      for (final glide in places.glides)
        glide.id: MatrixUtils.transformRect(
          glide.getTransformTo(this),
          Offset.zero & glide.stands,
        ),
    }, still: cut);
  }
}

class _RenderGlide extends RenderProxyBox {
  _RenderGlide(this.id, this._places);

  Object id;
  _Places? _places;
  var stands = Size.zero;

  set places(_Places? places) {
    if (places == _places) return;
    if (attached) _places?.glides.remove(this);
    _places = places;
    if (attached) _places?.glides.add(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _places?.glides.add(this);
  }

  @override
  void detach() {
    _places?.glides.remove(this);
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    stands = size;
  }

  // A step of the way draws this alone again: a kept picture, moved.
  @override
  bool get isRepaintBoundary => true;

  /// From where it stands to where it is drawn; null while it is there.
  Matrix4? get _way {
    final places = _places;
    final to = places?._stands[id], at = places?.drawn(id);
    if (to == null || at == null || at == to || to.isEmpty) return null;
    final scale = at.width / to.width;
    // By its top corner: one that is higher now still sets out from where it was.
    final move = at.topLeft - to.topLeft;
    return Matrix4.identity()
      ..translateByDouble(move.dx, move.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final room = _places?.room(id);
    if (room != null) {
      context.pushClipRect(
        true,
        offset,
        Rect.fromLTWH(0, 0, stands.width, room),
        super.paint,
      );
      return;
    }
    final way = _way;
    if (way == null) return super.paint(context, offset);
    context.pushTransform(true, offset, way, super.paint);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final way = _way;
    if (way == null) return super.hitTest(result, position: position);
    return result.addWithPaintTransform(
      transform: way,
      position: position,
      hitTest: (result, at) => super.hitTest(result, position: at),
    );
  }
}
