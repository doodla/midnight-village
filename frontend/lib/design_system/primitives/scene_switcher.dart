import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../core/perf/perf.dart';
import '../../core/router/back_policy.dart';
import '../feel/foot_guard.dart';
import '../feel/leaving.dart';
import '../feel/phase_change.dart';
import '../feel/watched.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import 'clock_candle.dart';
import 'layered_art.dart';
import 'screen_frame.dart';

export '../feel/phase_change.dart' show PhaseChange;

/// Shows [child] and, when [stage] changes, plays the change
/// [changeBetween] declares ([PhaseChange]): by default a crossfade
/// ([Motion.settle]); the nightfall and the dawn fold the leaving screen's
/// parts away over their sky and stand the arriving one's up.
///
/// A crossfade fades the new screen in over the old, which stays whole until
/// it is covered, then is no longer painted, however long a card still flies;
/// it stays in the tree, laid out, to the change's end. A declared sky is
/// drawn between the two; under both when parts fold. A change that names
/// parts moves each part of a screen on its own and fades the rest
/// (`PartedScreen`).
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
/// - The arriving screen takes no press meant for the last one's buttons
///   ([FootGuard]), and a press still down as its screen goes is let go.
/// - Reduce motion ([Motion.within]): a cut.
class SceneSwitcher<T> extends StatefulWidget {
  const SceneSwitcher({
    super.key,
    required this.stage,
    required this.child,
    required this.changeBetween,
    this.held = false,
    this.landed,
    this.byHand,
    this.late = Duration.zero,
  });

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

  /// Whether the player themself goes from one screen to the other, on this
  /// phone alone, or never does; null: their tap may have ([FootGuard]).
  final bool? Function(T from, T to)? byHand;
  final Duration late;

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
      Size(width, ScreenFrame.standingHeight(size, top)),
    );
  }

  @override
  State<SceneSwitcher<T>> createState() => _SceneSwitcherState<T>();
}

/// The ticker of a change's clock. A frame that builds a whole screen (the
/// change's first, or the one its data lands in) takes a phone long, and that
/// time would be a stretch of the motion never seen: [arrives] in such a frame
/// takes it off at the next tick. No later frame: nothing is taken off. What
/// the engine takes to draw the frame once handed over is still counted: it
/// tells of it in batches, too late to start by.
class _FromHandOver implements TickerProvider {
  _FromHandOver(this._vsync);

  final TickerProvider _vsync;
  Stopwatch? _since;
  var _last = Duration.zero;
  var _unseen = Duration.zero;

  /// A screen comes in with the frame being built: the clock goes on from when
  /// that frame is handed over.
  void arrives() => SchedulerBinding.instance.addPostFrameCallback(
    (_) => _since = GestureBinding.instance.samplingClock.stopwatch()..start(),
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
    required this.fromKey,
    required this.toKey,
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
  final GlobalKey fromKey;
  GlobalKey toKey;
  bool back;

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
    } else {
      fromInk = Watched(toInk, (ink) => ink < 1 ? 1 : 0);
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

  /// The shown screen's own key at rest: it keeps its state from arriving to
  /// leaving, in whatever layer it is then in.
  var _key = GlobalKey();

  final _foot = FootGuard();

  /// This switcher's own record of its moves ([Perf.recorder]).
  final _moves = Object();

  @override
  void dispose() {
    _foot.dispose();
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
    final done = run.back
        ? status == AnimationStatus.dismissed
        : status == AnimationStatus.completed;
    if (done) setState(_settle);
  }

  /// Whether the arriving screen's foot is drawn whole now: one that takes
  /// the last one's outline is from the start.
  bool _footStands() {
    final run = _run;
    if (run == null || run.back) return true;
    final foot = run.change.runs(const [
      ScreenPart.foot,
    ], leaving: false).single;
    return foot == null ||
        foot.beat.reshape ||
        run.controller.value >= foot.end;
  }

  void _touched() {
    if (_run != null) setState(_settle);
  }

  @override
  void didUpdateWidget(SceneSwitcher<T> old) {
    super.didUpdateWidget(old);
    if (old.stage != widget.stage) _foot.gone();
    // A waiting frame has nothing a hand was on its way to: what lands on it
    // is still the change that brought the frame.
    if (old.stage != widget.stage && !old.held) {
      _foot.arrive(
        byHand: widget.byHand?.call(old.stage, widget.stage),
        footStands: _footStands,
      );
    }
    final run = _run;
    if (old.held && !widget.held && _lands(old)) return;
    if (old.stage == widget.stage) return;
    if (run != null && old.stage == run.shown && widget.stage == run.other) {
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
        ..toKey = GlobalKey()
        .._ticks.arrives();
      return;
    }
    if (run == null && old.held && !widget.held) {
      _key = GlobalKey();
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
    final reduce = Motion.within(context, Motion.settle) == Duration.zero;
    if (reduce ||
        change.length == Duration.zero ||
        late >= change.length ||
        (late > Duration.zero && change.backwards)) {
      _key = GlobalKey();
      return;
    }
    final forward = change.backwards ? change.reversed : change;
    final arriving = GlobalKey();
    final next = _Run<T>(
      _FromHandOver(this),
      forward,
      length: forward.length,
      from: change.backwards ? widget.stage : old.stage,
      to: change.backwards ? old.stage : widget.stage,
      fromKey: change.backwards ? arriving : leaving,
      toKey: change.backwards ? leaving : arriving,
      back: change.backwards,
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
    next.start();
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
            live: true,
            leaving: false,
            change: null,
            clock: kAlwaysCompleteAnimation,
            pair: null,
            ink: kAlwaysCompleteAnimation,
            onTouch: null,
            foot: _foot,
            child: widget.child,
          ),
        ],
      );
    }
    final change = run.change;
    final from = _Layer(
      key: run.fromKey,
      live: run.back,
      leaving: true,
      change: change,
      clock: run.controller,
      pair: run.pair,
      ink: run.fromInk,
      onTouch: run.back ? _touched : null,
      foot: _foot,
      child: run.back ? widget.child : run.kept!,
    );
    final to = _Layer(
      key: run.toKey,
      live: !run.back,
      leaving: false,
      change: change,
      clock: run.controller,
      pair: run.pair,
      ink: run.toInk,
      onTouch: run.back ? null : _touched,
      foot: _foot,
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
          ? [?sky, from, to]
          // The new screen fades in over the old, which stays whole.
          : [from, ?sky, to],
    );
  }
}

/// One screen in the switcher: always the same shape of widgets, so a screen
/// keeps its state from arriving to leaving. The [live] one is the screen
/// shown: never behind anything that stops a touch, its semantics in from
/// the first frame; a touch on it while it moves settles the change
/// ([onTouch]) and presses what it lands on. The other is for the eyes only.
class _Layer extends StatelessWidget {
  const _Layer({
    super.key,
    required this.live,
    required this.leaving,
    required this.change,
    required this.clock,
    required this.pair,
    required this.ink,
    required this.onTouch,
    required this.foot,
    required this.child,
  });

  final bool live;
  final bool leaving;
  final PhaseChange? change;
  final Animation<double> clock;
  final PartPair? pair;
  final Animation<double> ink;
  final VoidCallback? onTouch;
  final FootGuard foot;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !live,
    child: BackMute(
      muted: !live,
      child: ExcludeSemantics(
        excluding: !live,
        child: Listener(
          onPointerDown: onTouch == null
              ? null
              : (down) => FootGuard.dropped(down) ? null : onTouch!(),
          onPointerUp: (_) => foot.lifted(),
          child: FadeTransition(
            opacity: ink,
            alwaysIncludeSemantics: true,
            child: RepaintBoundary(
              child: PartedScreen(
                change: change,
                clock: clock,
                leaving: leaving,
                pair: pair,
                child: LeavingScope(
                  leaving: !live || LeavingScope.of(context),
                  child: FootGuardScope(guard: foot, child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
