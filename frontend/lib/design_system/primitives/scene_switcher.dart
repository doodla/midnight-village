import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../core/perf/perf.dart';
import '../../core/router/back_policy.dart';
import '../feel/made_ahead.dart';
import '../feel/phase_change.dart';
import '../feel/stays.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'clock_candle.dart';
import 'layered_art.dart';
import 'screen_frame.dart';

export '../feel/made_ahead.dart' show SceneAhead;
export '../feel/phase_change.dart' show PhaseChange;

part 'scene_switcher_layer.dart';

/// Shows [child] and, when [stage] changes, plays the change
/// [changeBetween] declares ([PhaseChange]): by default a crossfade
/// ([Motion.settle]); the nightfall and the dawn fold the leaving screen's
/// parts away over their sky and stand the arriving one's up.
///
/// A crossfade fades the new screen in over the old, which stays whole. A
/// declared sky is drawn between the two; under both when parts fold. A
/// change that names parts moves each part of a screen on its own and fades
/// the rest (`PartedScreen`).
///
/// Nothing in here waits or blocks. A change's clock counts from when its
/// first frame, which builds the whole arriving screen, was handed over, and
/// goes on so after its data lands ([_FromHandOver]). The arriving screen is
/// in the tree from that frame, where it will rest; the leaving screen is for
/// the eyes only (no touch, no semantics), and everything that moves is a part
/// on its hinge or one fade of a layer already painted.
///
/// - [held]: the arriving screen's data is not there yet. Its waiting frame
///   is what arrives, and the data swaps in place (no second fade), or, once
///   the frame's board is up, lands on it as [landed] says. The data
///   naming another screen than the one held for, the change lands on that
///   one when the change to it is the same; else it settles on the frame and
///   plays the change from there to that screen. At rest, held, the data
///   naming another screen comes in in place too.
/// - The stage going back to the screen the change left (the server
///   refusing): the change runs back from where it is.
/// - [late]: how far into this change the table already is; a phone that
///   comes late plays only the landing, or past its end shows the screen.
/// - A touch during the change, or the next change, settles it at once; the
///   touch is the press of what it lands on, now drawn whole. The next change
///   plays from the settled screen.
/// - Reduce motion ([Motion.within]): a cut.
///
/// With [carries], what stays is one thing from screen to screen (`Stays`),
/// and the screen named in [ahead] is made while this one is quiet, a piece
/// at a time (`QuietSteps`, `AheadPart`), out of sight and out of reach, one
/// at most. The change to it takes it as it is; where the parts
/// [PhaseChange.standing] leaves standing are in the same place on both, that
/// form is played, and the leaving screen is let go as soon as it has gone.
/// Not made in time, the change is as it is without it, and waits for nothing.
/// It is thrown away when the phone's size, text, padding, language, skin or
/// motion changes, or it is no longer named; a new [SceneAhead.child] is taken in
/// when it is next quiet.
class SceneSwitcher<T> extends StatefulWidget {
  const SceneSwitcher({
    super.key,
    required this.stage,
    required this.child,
    required this.changeBetween,
    this.held = false,
    this.landed,
    this.late = Duration.zero,
    this.carries = false,
    this.ahead,
  }) : assert(carries || ahead == null);

  /// Which screen [child] is: a change is a new screen (equal stages are the
  /// same screen, whose [child] only has new values).
  final T stage;
  final Widget child;
  final PhaseChange Function(T from, T to) changeBetween;
  final bool held;

  /// The change to play when a held frame's data lands on [to]: mid-change,
  /// from the one [played] (null: the one played); at rest ([played] null),
  /// from the frame (null: the data comes in place).
  final PhaseChange? Function(PhaseChange? played, T to)? landed;
  final Duration late;
  final bool carries;
  final SceneAhead<T>? ahead;

  /// Decodes the layers of 04's header (the night's village) at the size its
  /// screen draws them, before the nightfall brings it in, so the card never
  /// stands under an empty header and the same decoded pictures are found;
  /// and the clock banner's candle. Not awaited.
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

/// The ticker of a change's clock. A frame that builds a whole screen (the
/// change's first, or the one its data lands in) takes a phone long, and that
/// time would be a stretch of the motion never seen: [arrives] in such a frame
/// takes it off at the next tick. No later frame: nothing is taken off.
class _FromHandOver implements TickerProvider {
  _FromHandOver(this._vsync);

  final TickerProvider _vsync;
  Stopwatch? _since;
  var _last = Duration.zero;
  var _unseen = Duration.zero;

  /// A screen comes in with the frame being built: the clock goes on from when
  /// that frame is handed over.
  void arrives() => SchedulerBinding.instance.addPostFrameCallback(
    (_) => _since = clock.stopwatch()..start(),
  );

  /// The clock is set going again, from where it is.
  void again() {
    _since = null;
    _last = _unseen = Duration.zero;
  }

  @override
  Ticker createTicker(TickerCallback onTick) => _vsync.createTicker((elapsed) {
    if (_since case final since?) {
      _since = null;
      final unseen = elapsed - _last - since.elapsed;
      if (unseen > Duration.zero) _unseen += unseen;
    }
    _last = elapsed;
    onTick(elapsed - _unseen);
  });
}

/// One change in motion, in its forward form: [from]'s screen leaves, [to]'s
/// arrives. [back]: it plays from its end, [from]'s screen the one shown.
class _Run<T> {
  _Run(
    this._ticks,
    this.change, {
    required Duration length,
    required this.from,
    required this.to,
    required this.fromScene,
    required this.toScene,
    required this.back,
  }) : controller = AnimationController(vsync: _ticks, duration: length) {
    _motions();
  }

  /// The change played; a held frame's data landing may go on with another
  /// of the same name ([SceneSwitcher.landed]).
  PhaseChange change;
  final _FromHandOver _ticks;
  final AnimationController controller;
  final T from;
  T to;
  final _Scene fromScene;
  _Scene toScene;
  bool back;

  /// The arriving screen was made ahead.
  var made = false;

  /// What both screens have stands ([PhaseChange.stands]): the leaving one
  /// holds it until it has [gone], then the arriving one.
  bool get stands => change.stands.isNotEmpty;
  var gone = false;

  /// Its two screens, each told the other (a part that reshapes).
  final pair = PartPair();

  /// The screen not shown now, as it was when it was left.
  Widget? kept;

  final _curves = <CurvedAnimation>[];
  Animation<double> toInk = kAlwaysCompleteAnimation;
  Animation<double> fromInk = kAlwaysCompleteAnimation;

  T get shown => back ? from : to;
  T get other => back ? to : from;

  Animation<double> _span(Curve curve) {
    final curved = CurvedAnimation(parent: controller, curve: curve);
    _curves.add(curved);
    return curved;
  }

  void _motions() {
    if (change.parted) return;
    if (change.beat(BeatKind.land) case final land?) {
      toInk = _span(change.span(land));
    }
    if (change.beat(BeatKind.leave) case final leave?) {
      fromInk = ReverseAnimation(_span(change.span(leave)));
    }
  }

  /// Sets it going, in the frame that builds the arriving screen.
  void start() {
    _go();
    _ticks.arrives();
  }

  /// Back the way it came, from where it is.
  void turn() {
    back = !back;
    _ticks.again();
    _go();
  }

  /// To the end of the way it is going.
  void _go() => back ? controller.reverse() : controller.forward();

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

  /// The screen shown at rest.
  late var _scene = _newScene();

  _Scene _newScene() => _Scene(widget.carries ? StayKeys() : null);

  _Ahead<T>? _ahead;
  late final _steps = QuietSteps(busy: () => _run != null);

  /// The phone the screen ahead is made for.
  Object? _phone;

  /// This switcher's own record of its moves ([Perf.recorder]).
  final _moves = Object();

  @override
  void initState() {
    super.initState();
    // From the start, so a finger already down when a screen is named counts.
    _steps.clear();
  }

  @override
  void dispose() {
    if (_run != null) Perf.recorder.moving(_moves, null);
    _run?.dispose();
    _steps.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _plan();
  }

  /// The screen ahead as [SceneSwitcher.ahead] names it now: thrown away,
  /// brought up to date, or begun, the last two when it is quiet.
  void _plan() {
    final wanted = widget.ahead;
    if (wanted == null) {
      _ahead = null;
      _steps.clear();
      return;
    }
    final phone = (
      MediaQuery.sizeOf(context),
      MediaQuery.textScalerOf(context),
      MediaQuery.paddingOf(context),
      MediaQuery.devicePixelRatioOf(context),
      MediaQuery.disableAnimationsOf(context),
      Localizations.maybeLocaleOf(context),
      context.skin,
    );
    if (phone != _phone || _ahead?.stage != wanted.stage) _ahead = null;
    _phone = phone;
    if (!identical(_ahead?.child, wanted.child)) {
      _steps.add(_make);
    }
  }

  void _make() {
    final wanted = widget.ahead;
    if (!mounted || wanted == null) return;
    setState(() {
      if (_ahead case final ahead?) {
        ahead.child = wanted.child;
      } else {
        _ahead = _Ahead(wanted, _newScene());
      }
    });
  }

  /// The screen made ahead for [stage], taken out to be shown; and whether
  /// it is whole and as [last] had it.
  (_Scene, bool)? _take(T stage, SceneAhead<T>? last) {
    final ahead = _ahead;
    if (ahead == null || ahead.stage != stage) return null;
    _ahead = null;
    final whole = identical(ahead.child, last?.child) && _steps.isEmpty;
    return (ahead.scene, whole);
  }

  /// Ends the change at once on the screen shown.
  _Scene _settle() {
    final run = _run;
    if (run == null) return _scene;
    _run = null;
    _scene = run.back ? run.fromScene : run.toScene;
    if (!run.back) _carry(run);
    Perf.recorder.moving(_moves, null);
    // Not from inside the controller's own notification.
    scheduleMicrotask(run.dispose);
    return _scene;
  }

  /// What stood goes over to the arriving screen.
  void _carry(_Run<T> run) {
    if (!run.stands || run.gone) return;
    run
      ..gone = true
      ..toScene.pieces = run.fromScene.pieces;
  }

  /// Lets the leaving screen go once nothing of it is left but what stands.
  void _ticked(_Run<T> run) {
    if (run != _run || run.back || run.gone) return;
    if (run.fromScene.drawn?.hasGone ?? false) setState(() => _carry(run));
  }

  void _status(_Run<T> run, AnimationStatus status) {
    if (run != _run) return;
    final done = run.back
        ? status == AnimationStatus.dismissed
        : status == AnimationStatus.completed;
    if (done) setState(_settle);
  }

  void _touched() {
    if (_run != null) setState(_settle);
  }

  @override
  void didUpdateWidget(SceneSwitcher<T> old) {
    super.didUpdateWidget(old);
    _changed(old);
    _plan();
  }

  void _changed(SceneSwitcher<T> old) {
    final run = _run;
    if (old.held && !widget.held && _lands(old)) return;
    if (old.stage == widget.stage) return;
    if (run != null &&
        !run.gone &&
        old.stage == run.shown &&
        widget.stage == run.other) {
      run
        ..kept = old.child
        ..turn();
      return;
    }
    if (run != null &&
        !run.back &&
        old.held &&
        old.stage == run.to &&
        widget.changeBetween(run.from, widget.stage).name == run.change.name) {
      run
        ..change = widget.landed?.call(run.change, widget.stage) ?? run.change
        ..to = widget.stage
        ..toScene = _newScene()
        ..made = false
        .._ticks.arrives();
      return;
    }
    if (run == null && old.held && !widget.held) {
      _scene = _newScene();
      return;
    }
    _play(old, widget.changeBetween(old.stage, widget.stage), widget.late);
  }

  /// The data of [old]'s held frame landed, on its screen or another.
  /// Mid-change, before the arriving board is up, it comes in place and
  /// stands on with the change; after that, or at rest, the change
  /// [SceneSwitcher.landed] names plays from the frame, starting on this
  /// frame. False: the change goes on as for any other new screen.
  bool _lands(SceneSwitcher<T> old) {
    final run = _run;
    final same = old.stage == widget.stage;
    if (run != null) {
      if (run.back || old.stage != run.to) return false;
      final board = run.change.beat(BeatKind.land, ScreenPart.board);
      if (board == null || run.controller.value < run.change.endOf(board)) {
        if (same) run._ticks.arrives();
        return same;
      }
    }
    final change = widget.landed?.call(null, widget.stage);
    if (change == null) return same;
    _play(old, change, Duration.zero);
    return true;
  }

  void _play(SceneSwitcher<T> old, PhaseChange change, Duration late) {
    final leaving = _settle();
    final made = _take(widget.stage, old.ahead);
    final arriving = made?.$1 ?? _newScene();
    final standing = change.standing;
    final stands =
        standing != null &&
        made != null &&
        made.$2 &&
        late == Duration.zero &&
        !change.backwards &&
        _standBoth(leaving, arriving, standing.stands);
    final reduce = Motion.within(context, Motion.settle) == Duration.zero;
    if (reduce ||
        change.length == Duration.zero ||
        late >= change.length ||
        (late > Duration.zero && change.backwards)) {
      if (stands) arriving.pieces = leaving.pieces;
      _scene = arriving;
      return;
    }
    final forward = switch (change) {
      _ when stands => standing,
      PhaseChange(backwards: true) => change.reversed,
      _ => change,
    };
    final next =
        _Run<T>(
            _FromHandOver(this),
            forward,
            length: forward.length,
            from: change.backwards ? widget.stage : old.stage,
            to: change.backwards ? old.stage : widget.stage,
            fromScene: change.backwards ? arriving : leaving,
            toScene: change.backwards ? leaving : arriving,
            back: change.backwards,
          )
          ..kept = old.child
          ..made = made != null;
    _run = next;
    Perf.recorder.moving(_moves, change.name);
    next.controller.addStatusListener((status) => _status(next, status));
    if (next.stands) next.controller.addListener(() => _ticked(next));
    if (next.back) {
      next.controller.value = 1;
    } else if (late > Duration.zero) {
      next.controller.value =
          forward.landsAt.inMicroseconds / forward.length.inMicroseconds;
    }
    next.start();
  }

  static bool _standBoth(_Scene from, _Scene to, List<Object> names) {
    final (leaving, arriving) = (from.drawn, to.drawn);
    return leaving != null &&
        arriving != null &&
        arriving.standsAs(leaving, names);
  }

  @override
  Widget build(BuildContext context) {
    final run = _run;
    if (run == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          _Layer(
            key: _scene.key,
            pieces: _scene.pieces,
            live: true,
            leaving: false,
            change: null,
            clock: kAlwaysCompleteAnimation,
            pair: null,
            ink: kAlwaysCompleteAnimation,
            onTouch: null,
            child: widget.child,
          ),
          if (_ahead case final ahead?)
            _Layer(
              key: ahead.scene.key,
              pieces: ahead.scene.pieces,
              hollow: true,
              presence: Presence.ahead,
              steps: _steps,
              live: false,
              leaving: false,
              change: null,
              clock: kAlwaysCompleteAnimation,
              pair: null,
              ink: kAlwaysCompleteAnimation,
              onTouch: null,
              child: ahead.child,
            ),
        ],
      );
    }
    final change = run.change;
    final from = _Layer(
      key: run.fromScene.key,
      pieces: run.fromScene.pieces,
      presence: run.back ? Presence.shown : Presence.leaving,
      live: run.back,
      leaving: true,
      change: change,
      clock: run.controller,
      pair: run.pair,
      ink: run.fromInk,
      onTouch: run.back ? _touched : null,
      child: run.back ? widget.child : run.kept!,
    );
    final to = _Layer(
      key: run.toScene.key,
      pieces: run.toScene.pieces,
      hollow: run.stands && !run.gone,
      presence: switch (run) {
        _Run(back: true) => Presence.leaving,
        _Run(made: true) => Presence.arriving,
        _ => Presence.shown,
      },
      live: !run.back,
      leaving: false,
      change: change,
      clock: run.controller,
      pair: run.pair,
      ink: run.toInk,
      onTouch: run.back ? null : _touched,
      child: run.back ? run.kept! : widget.child,
    );
    final sky = switch (change.sky) {
      final sky? => IgnorePointer(
        key: const ValueKey('sky'),
        child: ExcludeSemantics(
          child: Builder(builder: (context) => sky(context, run.controller)),
        ),
      ),
      null => null,
    };
    return Stack(
      fit: StackFit.expand,
      children: change.folds
          ? [?sky, if (!run.gone) from, to]
          // The new screen fades in over the old, which stays whole.
          : [if (!run.gone) from, ?sky, to],
    );
  }
}
