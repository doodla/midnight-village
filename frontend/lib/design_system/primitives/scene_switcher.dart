import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../core/perf/perf.dart';
import '../../core/router/back_policy.dart';
import '../feel/phase_change.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'clock_candle.dart';
import 'layered_art.dart';
import 'scene_arrival.dart';
import 'screen_frame.dart';

export '../feel/phase_change.dart' show PhaseChange, SceneKind;

part 'scene_switcher_edge.dart';

/// Shows [child] and, when [stage] changes, plays the change
/// [changeBetween] declares ([PhaseChange]): by default a crossfade
/// ([Motion.settle]); the dusk is a scene ([Motion.scene]); the dawn folds
/// the night's parts away over its sky and stands the talk's up.
///
/// A scene is made of nothing but the two screens, no picture of its own and
/// no dissolve: the arriving one is a sheet of paper lowered on a hard edge
/// over the other. A crossfade fades the new screen in over the old, which
/// stays whole. A declared sky is drawn between the two; under both when
/// parts fold. A change that names parts moves each part of a screen on its
/// own and fades the rest (`PartedScreen`).
///
/// Nothing in here waits or blocks. The arriving screen is in the tree from
/// the first frame, where it will rest (its slide does not move what a touch
/// lands on); the leaving screen and the edge are for the eyes only (no
/// touch, no semantics), and everything that moves is a slide or one fade of
/// a layer already painted.
///
/// - [held]: the arriving screen's data is not there yet. Its frame is what
///   arrives; the change goes to its `holdAt` and finishes when [held] goes,
///   the data swapping in place (no second fade). The data naming another
///   screen than the one held for, the change goes on and lands on that one
///   when the change to it is the same; else it settles on the frame and
///   plays the change from there to that screen. At rest, held, the data
///   naming another screen comes in in place too.
/// - The stage going back to the screen the change left (the server
///   refusing): the change runs back from where it is.
/// - [late]: how far into this change the table already is; a phone that
///   comes late plays only the landing, or past its end shows the screen.
/// - A touch during the change, or the next change, settles it at once. No
///   one presses a control they have not seen: a touch where the screen
///   shown is not drawn whole and at rest presses nothing in it; the next
///   one does. The next change plays from the settled screen.
/// - Reduce motion ([Motion.within]): one crossfade of the change's
///   `reduced` (none: a cut).
class SceneSwitcher<T> extends StatefulWidget {
  const SceneSwitcher({
    super.key,
    required this.stage,
    required this.child,
    required this.changeBetween,
    this.held = false,
    this.late = Duration.zero,
  });

  /// Which screen [child] is: a change is a new screen (equal stages are the
  /// same screen, whose [child] only has new values).
  final T stage;
  final Widget child;
  final PhaseChange Function(T from, T to) changeBetween;
  final bool held;
  final Duration late;

  /// The share of a scene the sheet takes to land (the rest it holds still):
  /// the arriving screen's primary button is on show by 60% of
  /// [Motion.scene].
  static const move = 0.85;

  /// How dark the table gets under the night coming down (the dusk).
  static const dusk = 0.5;

  /// Decodes the layers of the scene's arriving header (04's village) at
  /// the size its screen draws them, before the scene that brings it in, so
  /// a scene never lands on an empty header and the same decoded pictures
  /// are found; and the clock banner's candle. Not awaited.
  static void precacheHeader(BuildContext context) {
    ClockCandle.precache(context);
    final size = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    final width = size.width.clamp(0, ScreenFrame.maxWidth).toDouble();
    LayeredArt.precache(
      context,
      LayeredSceneId.nightVillage,
      Size(width, TopArtLayout.backdrop.height + top),
    );
  }

  @override
  State<SceneSwitcher<T>> createState() => _SceneSwitcherState<T>();
}

/// One change in motion, in its forward form: [from]'s screen leaves, [to]'s
/// arrives. [back]: it plays from its end, [from]'s screen the one shown.
class _Run<T> {
  _Run(
    TickerProvider vsync,
    this.change, {
    required Duration length,
    required this.from,
    required this.to,
    required this.fromKey,
    required this.toKey,
    required this.back,
    this.plain = false,
  }) : controller = AnimationController(vsync: vsync, duration: length) {
    _motions();
  }

  final PhaseChange change;
  final AnimationController controller;
  final T from;
  T to;
  final GlobalKey fromKey;
  GlobalKey toKey;
  bool back;

  /// One crossfade of the whole screen (reduce motion): no scene, no beats.
  final bool plain;

  /// The screen not shown now, as it was when it was left.
  Widget? kept;

  final _curves = <CurvedAnimation>[];
  Animation<double> toInk = kAlwaysCompleteAnimation;
  Animation<double> fromInk = kAlwaysCompleteAnimation;
  Animation<Offset> toSlide = const AlwaysStoppedAnimation(Offset.zero);
  Animation<Offset> fromSlide = const AlwaysStoppedAnimation(Offset.zero);
  Animation<double>? arrival;
  Animation<double> dim = kAlwaysDismissedAnimation;

  SceneKind? get scene => plain ? null : change.scene;

  static const _inked = 254.5 / 255;

  /// Whether the screen shown is not what is drawn, at rest, at [at] in a
  /// switcher of [size]; a touch there presses nothing.
  ///
  /// - Dusk: the night sheet not yet at rest; back, the table moved or
  ///   still under the sheet.
  /// - A change in parts (the dawn): the parts decide (`PartedScreen`: each
  ///   part of the arriving screen once it has landed); back, as a crossfade.
  /// - A crossfade: the arriving screen not at full ink (a land beat not
  ///   done); back, the leaving screen not whole again (a beat begun). Full
  ///   ink is within half a step of 255, as the eye and the no-added-wait
  ///   measure see it. Reduce motion's one fade is the whole change.
  bool unseen(Offset at, Size size) {
    if (plain) return true;
    final height = size.height;
    bool moved(Beat beat, bool Function(double done) test) => [
      if (beat.parts.isEmpty) null else ...beat.parts,
    ].any((part) => test(change.span(beat, part).transform(controller.value)));
    return switch ((change.scene, back)) {
      (SceneKind.dusk, false) => toSlide.value.dy.abs() * height > 0.5,
      (SceneKind.dusk, true) =>
        fromSlide.value.dy * height > 0.5 ||
            at.dy < (1 + toSlide.value.dy) * height,
      (null, false) when change.parted => false,
      (null, false) => change.beats.any(
        (beat) =>
            beat.kind == BeatKind.land && moved(beat, (done) => done < _inked),
      ),
      (null, true) => change.beats.any(
        (beat) =>
            beat.kind != BeatKind.carry &&
            moved(beat, (done) => done > 1 - _inked),
      ),
    };
  }

  T get shown => back ? from : to;
  T get other => back ? to : from;

  Animation<double> _span(Curve curve) {
    final curved = CurvedAnimation(parent: controller, curve: curve);
    _curves.add(curved);
    return curved;
  }

  void _motions() {
    if (plain) {
      toInk = _span(Motion.curve);
      return;
    }
    switch (change.scene) {
      case null when change.parted:
        break;
      case null:
        if (change.beat(BeatKind.land) case final land?) {
          toInk = _span(change.span(land));
        }
        if (change.beat(BeatKind.leave) case final leave?) {
          fromInk = ReverseAnimation(_span(change.span(leave)));
        }
      case SceneKind.dusk:
        final landing = arrival = _span(
          const Interval(0, SceneSwitcher.move, curve: Motion.curve),
        );
        toSlide = landing.drive(
          Tween(begin: const Offset(0, -1), end: Offset.zero),
        );
        fromSlide = landing.drive(
          Tween(begin: Offset.zero, end: const Offset(0, 0.03)),
        );
        dim = landing.drive(Tween<double>(begin: 0, end: SceneSwitcher.dusk));
    }
  }

  /// To the end of the way it is going, or to its hold while [held].
  void go({required bool held}) {
    final hold = back ? 1 - change.holdAt : change.holdAt;
    switch ((back, held)) {
      case (false, false):
        controller.forward();
      case (false, true):
        controller.animateTo(hold);
      case (true, false):
        controller.reverse();
      case (true, true):
        controller.animateBack(hold);
    }
  }

  void dispose() {
    for (final curve in _curves) {
      curve.dispose();
    }
    controller.dispose();
  }
}

class _SceneSwitcherState<T> extends State<SceneSwitcher<T>>
    with TickerProviderStateMixin {
  _Run<T>? _run;

  /// The shown screen's own key at rest: it keeps its state from arriving to
  /// leaving, in whatever layer it is then in.
  var _key = GlobalKey();

  final _rolls = Expando<PartRoll>();
  PartRoll _roll(GlobalKey key) => _rolls[key] ??= PartRoll();

  /// This switcher's own record of its moves ([Perf.recorder]).
  final _moves = Object();

  @override
  void dispose() {
    if (_run != null) Perf.recorder.moving(_moves, null);
    _run?.dispose();
    super.dispose();
  }

  /// Ends the change at once on the screen shown: its key.
  GlobalKey _settle() {
    final run = _run;
    if (run == null) return _key;
    _run = null;
    _key = run.back ? run.fromKey : run.toKey;
    Perf.recorder.moving(_moves, null);
    // Not from inside the controller's own notification.
    scheduleMicrotask(run.dispose);
    return _key;
  }

  void _status(_Run<T> run, AnimationStatus status) {
    if (run != _run) return;
    // A hold reached also says completed (or dismissed): only the end is.
    final value = run.controller.value;
    final done = run.back
        ? status == AnimationStatus.dismissed && value == 0
        : status == AnimationStatus.completed && value == 1;
    if (done) setState(_settle);
  }

  void _touched() {
    if (_run != null) setState(_settle);
  }

  @override
  void didUpdateWidget(SceneSwitcher<T> old) {
    super.didUpdateWidget(old);
    final run = _run;
    if (old.stage == widget.stage) {
      if (old.held && !widget.held && run != null && !run.plain) {
        run.go(held: false);
      }
      return;
    }
    if (run != null &&
        !run.plain &&
        old.stage == run.shown &&
        widget.stage == run.other) {
      run
        ..kept = old.child
        ..back = !run.back
        ..go(held: widget.held);
      return;
    }
    if (run != null &&
        !run.plain &&
        !run.back &&
        old.held &&
        old.stage == run.to &&
        widget.changeBetween(run.from, widget.stage).name == run.change.name) {
      run
        ..to = widget.stage
        ..toKey = GlobalKey()
        ..go(held: widget.held);
      return;
    }
    if (run == null && old.held && !widget.held) {
      _key = GlobalKey();
      return;
    }
    final leaving = _settle();
    final change = widget.changeBetween(old.stage, widget.stage);
    final reduce = Motion.within(context, Motion.settle) == Duration.zero;
    final late = widget.late;
    if ((reduce && change.reduced == Duration.zero) ||
        change.length == Duration.zero ||
        (!reduce && late >= change.length) ||
        (!reduce && late > Duration.zero && change.backwards)) {
      _key = GlobalKey();
      return;
    }
    final forward = change.backwards ? change.reversed : change;
    final arriving = GlobalKey();
    final next = _Run<T>(
      this,
      forward,
      length: reduce ? change.reduced : forward.length,
      from: change.backwards ? widget.stage : old.stage,
      to: change.backwards ? old.stage : widget.stage,
      fromKey: change.backwards ? arriving : leaving,
      toKey: change.backwards ? leaving : arriving,
      back: change.backwards && !reduce,
      plain: reduce,
    )..kept = old.child;
    _run = next;
    Perf.recorder.moving(_moves, change.name);
    next.controller.addStatusListener((status) => _status(next, status));
    if (next.back) {
      next.controller.value = 1;
    } else if (late > Duration.zero) {
      next.controller.value =
          forward.landsAt.inMicroseconds / forward.length.inMicroseconds;
    }
    next.go(held: widget.held && !reduce);
  }

  @override
  Widget build(BuildContext context) {
    final run = _run;
    if (run == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          _Layer(
            key: _key,
            roll: _roll(_key),
            after: null,
            live: true,
            leaving: false,
            change: null,
            clock: kAlwaysCompleteAnimation,
            ink: kAlwaysCompleteAnimation,
            slide: const AlwaysStoppedAnimation(Offset.zero),
            arrival: null,
            onTouch: null,
            unseen: null,
            child: widget.child,
          ),
        ],
      );
    }
    final change = run.plain ? null : run.change;
    final from = _Layer(
      key: run.fromKey,
      roll: _roll(run.fromKey),
      after: null,
      live: run.back,
      leaving: true,
      change: change,
      clock: run.controller,
      ink: run.fromInk,
      slide: run.fromSlide,
      arrival: null,
      onTouch: run.back ? _touched : null,
      unseen: run.back ? run.unseen : null,
      child: run.back ? widget.child : run.kept!,
    );
    final to = _Layer(
      key: run.toKey,
      roll: _roll(run.toKey),
      after: run.back ? null : _roll(run.fromKey),
      live: !run.back,
      leaving: false,
      change: change,
      clock: run.controller,
      ink: run.toInk,
      slide: run.toSlide,
      arrival: run.arrival,
      onTouch: run.back ? null : _touched,
      unseen: run.back ? null : run.unseen,
      child: run.back ? run.kept! : widget.child,
    );
    final dim = _Dim(
      key: const ValueKey('dim'),
      slide: run.fromSlide,
      dim: run.dim,
    );
    final sky = switch (change?.sky) {
      final sky? => IgnorePointer(
        key: const ValueKey('sky'),
        child: ExcludeSemantics(
          child: Builder(builder: (context) => sky(context, run.controller)),
        ),
      ),
      null => null,
    };
    final scene = run.scene;
    final edge = scene == null
        ? null
        : _Edge(key: const ValueKey('scene'), slide: run.toSlide);
    return Stack(
      fit: StackFit.expand,
      children: [
        ...switch (scene) {
          // The night sheet is lowered over the table, which dims.
          SceneKind.dusk => [from, dim, ?sky, to],
          null when change?.folds ?? false => [?sky, from, to],
          // The new screen fades in over the old, which stays whole.
          null => [from, ?sky, to],
        },
        ?edge,
      ],
    );
  }
}

/// One screen in the switcher: always the same shape of widgets, so a screen
/// keeps its state from arriving to leaving. The [live] one is the screen
/// shown: never behind anything that stops a touch, its semantics in from
/// the first frame, and what it slides does not move where a touch lands; a
/// touch on it while it moves settles the change ([onTouch]), and reaches
/// nothing in it where it is [unseen]. The other is for the eyes only.
class _Layer extends StatelessWidget {
  const _Layer({
    super.key,
    required this.live,
    required this.leaving,
    required this.change,
    required this.clock,
    required this.ink,
    required this.slide,
    required this.arrival,
    required this.onTouch,
    required this.unseen,
    required this.roll,
    required this.after,
    required this.child,
  });

  final bool live;
  final bool leaving;
  final PhaseChange? change;
  final Animation<double> clock;
  final Animation<double> ink;
  final Animation<Offset> slide;
  final Animation<double>? arrival;
  final VoidCallback? onTouch;
  final bool Function(Offset at, Size size)? unseen;
  final PartRoll roll;
  final PartRoll? after;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !live,
    child: BackMute(
      muted: !live,
      child: ExcludeSemantics(
        excluding: !live,
        child: Listener(
          onPointerDown: onTouch == null ? null : (_) => onTouch!(),
          child: _Unseen(
            unseen: unseen,
            child: SlideTransition(
              position: slide,
              transformHitTests: !live,
              child: FadeTransition(
                opacity: ink,
                alwaysIncludeSemantics: true,
                child: RepaintBoundary(
                  child: PartedScreen(
                    change: change,
                    clock: clock,
                    leaving: leaving,
                    live: live,
                    roll: roll,
                    after: after,
                    child: SceneArrival(
                      progress: arrival,
                      scene: arrival == null ? null : clock,
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Takes a touch where [unseen] says the screen has not landed, and passes
/// it to nothing under it.
class _Unseen extends SingleChildRenderObjectWidget {
  const _Unseen({required this.unseen, super.child});

  final bool Function(Offset at, Size size)? unseen;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderUnseen(unseen);

  @override
  void updateRenderObject(BuildContext context, _RenderUnseen renderObject) {
    renderObject.unseen = unseen;
  }
}

class _RenderUnseen extends RenderProxyBox {
  _RenderUnseen(this.unseen);

  bool Function(Offset at, Size size)? unseen;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      (unseen?.call(position, size) ?? false)
      ? size.contains(position)
      : super.hitTest(result, position: position);
}
