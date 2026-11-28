import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../layout/space.dart';

/// The cards that are carried from one screen to their place on the next.
enum CardFlightTag {
  /// The player's own card: 04's card to "You" on the night board.
  own,
}

/// Where a change of screen can carry a card from one screen to the next
/// (the table shell, around its `SceneSwitcher`): the [stage] is the screen
/// shown, as the switcher has it. A card flies only from the screen shown
/// just before the one it lands on ([CardFlightFrom] to [CardFlightTo]), so
/// a screen between them (05) means no flight.
class CardFlight<T> extends StatefulWidget {
  const CardFlight({super.key, required this.stage, required this.child});

  final T stage;
  final Widget child;

  /// The flying card's picture, for a test to find it.
  static const flyingKey = ValueKey<String>('card-flight');

  @override
  State<CardFlight<T>> createState() => _CardFlightState<T>();
}

class _CardFlightState<T> extends State<CardFlight<T>> {
  final _sky = _Sky();

  @override
  void initState() {
    super.initState();
    _sky.stage = widget.stage;
  }

  @override
  void didUpdateWidget(CardFlight<T> old) {
    super.didUpdateWidget(old);
    if (old.stage == widget.stage) return;
    _sky.before = old.stage;
    _sky.stage = widget.stage;
  }

  @override
  Widget build(BuildContext context) =>
      _SkyScope(sky: _sky, child: widget.child);
}

/// The screens a card can fly between, and the cards that can take off.
class _Sky {
  Object? stage;
  Object? before;
  final from = <CardFlightTag, _Spot>{};
}

/// One end of a flight: the box its picture is drawn in, and whether it is
/// hidden while the card flies.
class _Spot {
  _Spot(this.stage);

  final Object? stage;
  _PictureBox? picture;

  /// Where its picture was last drawn, on the screen, and its size as last
  /// laid out.
  Rect? lastRect;
  Size? size;
  final hidden = ValueNotifier(false);

  /// The flight landing here, from its take-off on.
  Animation<double>? flight;
}

class _SkyScope extends InheritedWidget {
  const _SkyScope({required this.sky, required super.child});

  final _Sky sky;

  static _Sky? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_SkyScope>()?.sky;

  @override
  bool updateShouldNotify(_SkyScope old) => sky != old.sky;
}

class _SpotScope extends InheritedWidget {
  const _SpotScope({required this.spot, required super.child});

  final _Spot? spot;

  static _Spot? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SpotScope>()?.spot;

  @override
  bool updateShouldNotify(_SpotScope old) => spot != old.spot;
}

/// Where a card takes off ([tag]): the [CardFlightPicture] inside [child]
/// is the card, hidden from the frame it flies; [whole] hides all of
/// [child] then (a face held up is put away: the flight carries a back).
class CardFlightFrom extends StatefulWidget {
  const CardFlightFrom({
    super.key,
    required this.tag,
    this.whole = false,
    required this.child,
  });

  final CardFlightTag tag;
  final bool whole;
  final Widget child;

  @override
  State<CardFlightFrom> createState() => _CardFlightFromState();
}

class _CardFlightFromState extends State<CardFlightFrom> {
  _Sky? _sky;
  _Spot? _spot;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sky != null) return;
    final sky = _sky = _SkyScope.of(context);
    if (sky == null) return;
    sky.from[widget.tag] = _spot = _Spot(sky.stage);
  }

  @override
  void dispose() {
    final sky = _sky;
    final spot = _spot;
    final tag = widget.tag;
    // Kept to the end of the frame it leaves in: the card landing in that
    // frame still takes off from where it was last drawn.
    if (sky != null && spot != null) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (sky.from[tag] == spot) sky.from.remove(tag);
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _SpotScope(
    spot: _spot,
    child: _Hide(spot: widget.whole ? _spot : null, child: widget.child),
  );
}

/// Where a card lands ([tag]): when the screen it is on comes straight after
/// the one its card took off from, the card is carried from there to the
/// [CardFlightPicture] inside [child] over [Motion.carry] on [Motion.curve],
/// drawn above both screens as [flying] (its picture at rest, laid out at the
/// size it lands at); only the picture in [child] is hidden until it lands,
/// and shown in the frame the flying one goes: the rest of [child] is drawn
/// from the first frame, a [CardFlightAbove] in it above the flying card.
/// Null [flying], or reduce motion: no flight. A finger landing on [child]
/// lands it at once; nothing else waits on it, and every touch goes through
/// it.
class CardFlightTo extends StatefulWidget {
  const CardFlightTo({
    super.key,
    required this.tag,
    required this.flying,
    required this.child,
  });

  final CardFlightTag tag;
  final WidgetBuilder? flying;
  final Widget child;

  @override
  State<CardFlightTo> createState() => _CardFlightToState();
}

class _CardFlightToState extends State<CardFlightTo>
    with SingleTickerProviderStateMixin {
  final _spot = _Spot(null);
  final _portal = OverlayPortalController();
  AnimationController? _flight;
  Rect? _from;
  var _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    _takeOff();
  }

  void _takeOff() {
    final sky = _SkyScope.of(context);
    final from = sky?.from[widget.tag];
    if (sky == null || from == null || from.stage != sky.before) return;
    final duration = Motion.within(context, Motion.carry);
    final picture = from.picture;
    final rect = picture != null && picture.attached && picture.hasSize
        ? picture.drawnRect
        : from.lastRect;
    if (widget.flying == null || duration == Duration.zero || rect == null) {
      return;
    }
    sky.from.remove(widget.tag);
    from.hidden.value = true;
    _spot.hidden.value = true;
    _from = rect;
    _flight = AnimationController(vsync: this, duration: duration)
      ..addStatusListener((status) {
        // Drawn once more where it lands, then the card itself is.
        if (status != AnimationStatus.completed) return;
        SchedulerBinding.instance.scheduleFrameCallback((_) => _land());
      });
    _spot.flight = _flight;
    // Its clock starts once the frame it takes off in is drawn: that frame
    // builds the whole board, and a slow one would eat the start of the move.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _from != null) _flight?.forward();
    });
    _portal.show();
  }

  void _land() {
    if (!mounted || _from == null) return;
    _from = null;
    _flight?.stop();
    _spot.hidden.value = false;
    if (_portal.isShowing) _portal.hide();
  }

  @override
  void dispose() {
    _flight?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayChildBuilder: (context) => switch ((_from, _flight)) {
      (final from?, final flight?) => IgnorePointer(
        child: ExcludeSemantics(
          child: _Flying(
            flight: flight,
            from: from,
            to: _spot,
            child: KeyedSubtree(
              key: CardFlight.flyingKey,
              child: widget.flying!(context),
            ),
          ),
        ),
      ),
      _ => const SizedBox.shrink(),
    },
    child: Listener(
      onPointerDown: (_) => _land(),
      child: _SpotScope(spot: _spot, child: widget.child),
    ),
  );
}

/// A part of a landing card that lies over its picture (the owner's token on
/// its edge): while the card flies it is drawn where it is, above the flying
/// card, so the card lands under it and nothing on the board changes as it
/// lands. Outside a [CardFlightTo], just [child].
class CardFlightAbove extends StatefulWidget {
  const CardFlightAbove({super.key, required this.child});

  final Widget child;

  @override
  State<CardFlightAbove> createState() => _CardFlightAboveState();
}

class _CardFlightAboveState extends State<CardFlightAbove> {
  final _portal = OverlayPortalController();

  /// Where it is drawn in place; hidden there while the card flies.
  final _here = _Spot(null);
  _Spot? _landing;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final landing = _SpotScope.of(context);
    if (landing == _landing) return;
    _landing?.hidden.removeListener(_follow);
    _landing = landing?..hidden.addListener(_follow);
    _follow();
  }

  void _follow() {
    final flying = _landing?.hidden.value ?? false;
    _here.hidden.value = flying;
    if (flying == _portal.isShowing) return;
    if (flying) {
      _portal.show();
    } else {
      _portal.hide();
    }
  }

  @override
  void dispose() {
    _landing?.hidden.removeListener(_follow);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final landing = _landing;
    if (landing == null) return widget.child;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) => IgnorePointer(
        child: ExcludeSemantics(
          child: _Flying(
            flight: landing.flight ?? kAlwaysCompleteAnimation,
            from: Rect.zero,
            to: _here,
            pinned: true,
            child: widget.child,
          ),
        ),
      ),
      child: _Pin(spot: _here, child: widget.child),
    );
  }
}

class _Pin extends SingleChildRenderObjectWidget {
  const _Pin({required this.spot, super.child});

  final _Spot spot;

  @override
  RenderObject createRenderObject(BuildContext context) => _PictureBox(spot);

  @override
  void updateRenderObject(BuildContext context, _PictureBox renderObject) =>
      renderObject.spot = spot;
}

/// The card's picture at either end of a flight: where it is drawn is where
/// the flight starts or ends, and it is hidden while its card flies.
class CardFlightPicture extends SingleChildRenderObjectWidget {
  const CardFlightPicture({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _PictureBox(_SpotScope.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _PictureBox).spot = _SpotScope.of(context);
}

class _Hide extends SingleChildRenderObjectWidget {
  const _Hide({required this.spot, super.child});

  final _Spot? spot;

  @override
  RenderObject createRenderObject(BuildContext context) => _HideBox(spot);

  @override
  void updateRenderObject(BuildContext context, _HideBox renderObject) =>
      renderObject.spot = spot;
}

/// Paints its child unless its spot's card is flying; laid out and hit as
/// always.
class _HideBox extends RenderProxyBox {
  _HideBox(this._spot);

  _Spot? _spot;

  set spot(_Spot? value) {
    if (value == _spot) return;
    if (attached) _leave();
    _spot = value;
    if (attached) _join();
    markNeedsPaint();
  }

  bool get _hidden => _spot?.hidden.value ?? false;

  void _join() => _spot?.hidden.addListener(markNeedsPaint);

  void _leave() => _spot?.hidden.removeListener(markNeedsPaint);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _join();
  }

  @override
  void detach() {
    _leave();
    super.detach();
  }

  @override
  bool paintsChild(RenderBox child) => !_hidden;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_hidden) super.paint(context, offset);
  }
}

class _PictureBox extends _HideBox {
  _PictureBox(super.spot);

  Rect get drawnRect =>
      MatrixUtils.transformRect(getTransformTo(null), Offset.zero & size);

  @override
  void _join() {
    super._join();
    _spot?.picture = this;
  }

  @override
  void _leave() {
    if (_spot?.picture == this) _spot?.picture = null;
    super._leave();
  }

  @override
  void performLayout() {
    super.performLayout();
    _spot?.size = size;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _spot?.lastRect = drawnRect;
    super.paint(context, offset);
  }
}

class _Flying extends SingleChildRenderObjectWidget {
  const _Flying({
    required this.flight,
    required this.from,
    required this.to,
    this.pinned = false,
    super.child,
  });

  final Animation<double> flight;
  final Rect from;
  final _Spot to;
  final bool pinned;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _FlightBox(flight, from, to, pinned: pinned);

  @override
  void updateRenderObject(BuildContext context, _FlightBox renderObject) =>
      renderObject
        ..flight = flight
        ..from = from
        ..to = to
        ..pinned = pinned;
}

/// The overlay's whole size; its child, laid out at the landing picture's
/// size, drawn from [from] to the landing picture's rect, scaled and moved
/// together on [Motion.curve] by the flight's time; [pinned], drawn where
/// the landing picture is in every frame of the flight, as faded as it is
/// (the screen it is on fading in).
class _FlightBox extends RenderBox with RenderObjectWithChildMixin<RenderBox> {
  _FlightBox(this._flight, this.from, this.to, {required this.pinned});

  Animation<double> _flight;
  Rect from;
  _Spot to;
  bool pinned;

  set flight(Animation<double> value) {
    if (value == _flight) return;
    if (attached) _flight.removeListener(markNeedsLayout);
    _flight = value;
    if (attached) _flight.addListener(markNeedsLayout);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _flight.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _flight.removeListener(markNeedsLayout);
    super.detach();
  }

  Size get _landing => to.size ?? from.size;

  @override
  void performLayout() {
    size = constraints.biggest;
    child?.layout(BoxConstraints.tight(_landing));
  }

  /// The card's rect now, in this box.
  Rect get _rect {
    final box = to.picture;
    final end = box != null && box.attached && box.hasSize
        ? box.drawnRect
        : from;
    final now = pinned
        ? end
        : Rect.lerp(from, end, Motion.curve.transform(_flight.value))!;
    final back = Matrix4.tryInvert(getTransformTo(null));
    return back == null ? now : MatrixUtils.transformRect(back, now);
  }

  Matrix4 get _matrix {
    final rect = _rect;
    final child = this.child!.size;
    return Matrix4.translationValues(rect.left, rect.top, 0)..scaleByDouble(
      child.width == 0 ? 1 : rect.width / child.width,
      child.height == 0 ? 1 : rect.height / child.height,
      1,
      1,
    );
  }

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      false;

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.multiply(_matrix);

  /// The fades over the landing picture.
  int get _alpha {
    var alpha = 1.0;
    for (var box = to.picture?.parent; box != null; box = box.parent) {
      if (box is RenderAnimatedOpacity) alpha *= box.opacity.value;
      if (box is RenderOpacity) alpha *= box.opacity;
    }
    return Color.getAlphaFromOpacity(alpha);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (pinned) {
      context.pushOpacity(
        offset,
        _alpha,
        (context, offset) => _paintAt(context, offset, child),
      );
      return;
    }
    _paintAt(context, offset, child);
  }

  void _paintAt(PaintingContext context, Offset offset, RenderBox child) {
    context.pushTransform(
      needsCompositing,
      offset,
      _matrix,
      (context, offset) => context.paintChild(child, offset),
    );
  }
}
