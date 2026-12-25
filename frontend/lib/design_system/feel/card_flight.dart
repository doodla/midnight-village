import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'foot_guard.dart';
import '../layout/space.dart';
import 'phase_change.dart';

part 'card_flight_boxes.dart';

/// The cards that are carried from one screen to their place on the next.
enum CardFlightTag {
  /// The player's own card: 04's card to "You" on the night board.
  own,
}

/// Where a change of screen can carry a card from one screen to the next
/// (the table shell, around its `SceneSwitcher`): the [stage] is the screen
/// shown, as the switcher has it, and [changeBetween] the change it plays.
/// A card flies only where that change declares it ([Carry]: tags, from a
/// [CardFlightFrom] to a [CardFlightTo]), in its carry beat, and only from
/// the screen shown just before the one it lands on, so a screen between
/// them (05) means no flight. The next change lands every card in flight.
class CardFlight<T> extends StatefulWidget {
  const CardFlight({
    super.key,
    required this.stage,
    required this.changeBetween,
    required this.child,
  });

  final T stage;
  final PhaseChange Function(T from, T to) changeBetween;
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
    for (final land in [..._sky.landings]) {
      land();
    }
    _sky.before = old.stage;
    _sky.stage = widget.stage;
    _sky.change = widget.changeBetween(old.stage, widget.stage);
  }

  @override
  Widget build(BuildContext context) =>
      _SkyScope(sky: _sky, child: widget.child);
}

/// The screens a card can fly between, and the cards that can take off.
class _Sky {
  Object? stage;
  Object? before;
  PhaseChange? change;
  final from = <Object, _Spot>{};

  /// The flights in the air: each lands at once when called.
  final landings = <VoidCallback>{};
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
/// is the card; all of [child] is hidden from the frame it flies until it
/// goes (the flight carries a back: a face up or turning, held or let go,
/// goes with it and never turns back into sight).
class CardFlightFrom extends StatefulWidget {
  const CardFlightFrom({super.key, required this.tag, required this.child});

  /// A [CardFlightTag], or any other tag a change's [Carry] names.
  final Object tag;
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
    child: _Hide(spot: _spot, child: widget.child),
  );
}

/// Where a card lands ([tag]): when the screen it is on comes straight after
/// the one its card took off from, and the change declares the carry, the
/// card is carried from there to the [CardFlightPicture] inside [child] in
/// the change's carry beat on [Motion.curve] (several declared to one tag:
/// each from its place, gathering here),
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

  final Object tag;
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
  Animation<double>? _time;
  Rect? _from;

  /// The other cards gathering here, each from where it was drawn.
  var _also = <Rect>[];
  var _asked = false;
  _Sky? _sky;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    _takeOff();
  }

  static Rect? _drawn(_Spot spot) {
    final picture = spot.picture;
    return picture != null && picture.attached && picture.hasSize
        ? picture.drawnRect
        : spot.lastRect;
  }

  void _takeOff() {
    final sky = _SkyScope.of(context);
    final change = sky?.change;
    final beat = change?.beat(BeatKind.carry);
    if (sky == null || change == null || beat == null) return;
    final spots = [
      for (final carry in change.carries)
        if (carry.to == widget.tag)
          if (sky.from[carry.from] case final spot?
              when spot.stage == sky.before)
            if (_drawn(spot) != null) spot,
    ];
    final duration = Motion.within(context, beat.at + beat.length);
    if (widget.flying == null || duration == Duration.zero || spots.isEmpty) {
      return;
    }
    final rect = _drawn(spots.first)!;
    for (final from in spots) {
      from.hidden.value = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        sky.from.removeWhere((_, spot) => spot == from);
      });
    }
    _spot.hidden.value = true;
    _from = rect;
    _also = [for (final from in spots.skip(1)) _drawn(from)!];
    final flight = _flight =
        AnimationController(vsync: this, duration: duration)
          ..addStatusListener((status) {
            // Drawn once more where it lands, then the card itself is.
            if (status != AnimationStatus.completed) return;
            SchedulerBinding.instance.scheduleFrameCallback((_) => _land());
          });
    _time = beat.at == Duration.zero
        ? flight
        : CurvedAnimation(
            parent: flight,
            curve: Interval(
              beat.at.inMicroseconds / duration.inMicroseconds,
              1,
            ),
          );
    _spot.flight = _time;
    _sky = sky..landings.add(_land);
    // Its clock starts once the frame it takes off in is drawn: that frame
    // builds the whole board, and a slow one would eat the start of the move.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _from != null) _flight?.forward();
    });
    _portal.show();
  }

  void _land() {
    _sky?.landings.remove(_land);
    if (!mounted || _from == null) return;
    _from = null;
    _also = [];
    _flight?.stop();
    _spot.hidden.value = false;
    if (_hideSoon(_portal)) setState(() {});
  }

  @override
  void dispose() {
    _sky?.landings.remove(_land);
    if (_time case final CurvedAnimation time) time.dispose();
    _flight?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayChildBuilder: (context) => switch ((_from, _time)) {
      (final from?, final flight?) => IgnorePointer(
        child: ExcludeSemantics(
          child: Stack(
            fit: StackFit.expand,
            children: [
              for (final (i, also) in _also.indexed)
                _Flying(
                  flight: flight,
                  from: also,
                  to: _spot,
                  child: KeyedSubtree(
                    key: ValueKey(('card-flight', i)),
                    child: widget.flying!(context),
                  ),
                ),
              _Flying(
                flight: flight,
                from: from,
                to: _spot,
                child: KeyedSubtree(
                  key: CardFlight.flyingKey,
                  child: widget.flying!(context),
                ),
              ),
            ],
          ),
        ),
      ),
      _ => const SizedBox.shrink(),
    },
    child: Listener(
      onPointerDown: (down) {
        if (!FootGuard.dropped(down)) _land();
      },
      child: _SpotScope(spot: _spot, child: widget.child),
    ),
  );
}

/// Hides [portal]; while the tree is being built (the next change landing a
/// card in the air) a portal cannot be, so it goes after that frame, and true
/// says its child must be drawn empty in this one.
bool _hideSoon(OverlayPortalController portal) {
  if (!portal.isShowing) return false;
  final binding = SchedulerBinding.instance;
  if (binding.schedulerPhase != SchedulerPhase.persistentCallbacks) {
    portal.hide();
    return false;
  }
  binding.addPostFrameCallback((_) {
    if (portal.isShowing) portal.hide();
  });
  return true;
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
      _hideSoon(_portal);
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
