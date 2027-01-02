import 'dart:ui'
    show
        FramePhase,
        FrameTiming,
        PlatformDispatcher,
        PointerChange,
        PointerDataPacket;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../layout/space.dart';

/// Keeps a press meant for the last screen's button off the next screen's.
/// Every screen has its button in the same place, so a finger on its way to
/// one as the screen changes would press the other: a night's confirm marked
/// its player ready to vote.
///
/// When a screen changed by itself (the clock, the server, a friend), the
/// arriving one's foot (`ScreenPart.foot`) takes no press that lands within
/// [Motion.footWakes] of its first drawn frame, however late a busy phone
/// hears of it. After the player's own tap, soon answered, it answers as soon
/// as it is there, but for the second half of a double tap. A press let go
/// does nothing at all: it shows no press and does not settle the change.
///
/// As long, no tap presses anything of the arriving screen where a button of the
/// last one's foot was ([ButtonMark]): a finger on its way to Ready ticked the centre card
/// that came in its place. A hold and a scroll are nobody's mistake.
///
/// A finger that goes on tapping was not meant for the new screen either: a
/// press that soon follows one let go, on the same spot, is let go too, until
/// [Motion.tapsRunOn] of the change are over. Anywhere else it is heard.
///
/// The rest of the screen answers from the first frame, and so does all of it
/// after a screen that had no foot, once a half second begun is over.
///
/// And a press whose finger is still down as its screen goes does nothing on
/// its lift, wherever on that screen it was ([gone]). Only a press: a hold
/// that has the finger keeps it, and so does a sheet over both screens.
///
/// Told of a new screen by `SceneSwitcher`, asked by the foot itself where a
/// finger lands: nothing is rebuilt or drawn for it. A screen reader and the
/// keyboard aim at a named button, never at a place: they are not held back.
class FootGuard with WidgetsBindingObserver {
  /// How soon a change must follow the tap that made it to be its answer.
  /// After a longer wait the player may be pressing again: it starts where the
  /// double tap ends.
  static const _answers = kDoubleTapTimeout;

  /// The feet on the screen now.
  final feet = <RenderBox>{};

  /// The buttons on the screen now ([ButtonMark]).
  final _buttons = <RenderBox>{};

  FootGuard() {
    _Fingers.listen();
    SchedulerBinding.instance.addTimingsCallback(_drawn);
    WidgetsBinding.instance.addObserver(this);
  }

  void dispose() {
    _arrivals++;
    SchedulerBinding.instance.removeTimingsCallback(_drawn);
    WidgetsBinding.instance.removeObserver(this);
  }

  /// A phone that slept may come back with its clocks apart.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _Fingers.forget();
  }

  Stopwatch? _acted;
  Stopwatch? _lifted;

  /// Since the first frame of the change, and since the first that shows the
  /// arriving foot.
  Stopwatch? _began;
  Stopwatch? _seen;

  /// The change's first frame, and whether the browser has told of any
  /// picture of the change.
  int? _beganFrame;
  var _told = false;
  Duration? _sleeps;

  /// The change is the player's own tap, soon answered: it sleeps out the
  /// double tap from the change on, however late the foot stands.
  var _own = false;

  /// The first frame that shows the arriving screen, and how long after it was
  /// built the phone had it on the glass; null, it was not told of it yet.
  int? _frame;
  Duration? _glass;

  /// A browser draws behind the app, seconds behind on a slow phone, and says
  /// of each picture when it is there. Until it does, while more are drawn,
  /// nobody has seen it. It is never asked: a phone that busy draws no more.
  @visibleForTesting
  static var drawsBehind = kIsWeb;

  /// The foot answers by then, whatever the browser says or does not.
  static const _most = Duration(seconds: 1);

  /// The word of a browser that keeps up is here by then: it tells of its
  /// pictures ten times a second.
  static const _soon = Duration(milliseconds: 200);

  /// Whether this browser has told of any picture: one that never does is not
  /// waited for.
  @visibleForTesting
  static var tells = false;
  var _arrivals = 0;
  static int? _dropped;

  static Stopwatch _start() =>
      GestureBinding.instance.samplingClock.stopwatch()..start();

  /// Where the buttons of the last screen's foot lay as it went: no more of
  /// it, as names may stand there too.
  var _last = const <Rect>[];

  /// Whether a finger landing [at] was on its way to a button that has just
  /// gone.
  bool lastButton(Offset at) =>
      _last.any((was) => was.contains(at)) && letsGo(at);

  /// Whether the foot lets a press [at] go: it sleeps, or the press is one more
  /// of those it let go.
  bool letsGo(Offset at) => asleep || _runsOn(at);

  /// The presses of this change that were let go, the last on each spot: two
  /// fingers that drum in turn each have their own.
  final _before = <_LetGoPress>[];

  bool _runsOn(Offset at) {
    final began = _began;
    return began != null &&
        began.elapsed - _Fingers.late < Motion.tapsRunOn &&
        _before.any((press) => press.near(at) && press.justNow);
  }

  bool _inFoot(RenderObject button) {
    for (RenderObject? at = button; at != null; at = at.parent) {
      if (feet.contains(at)) return true;
    }
    return false;
  }

  /// The fingers down on a button of the screen now, each its tap to be.
  final pressing = <int>{};

  /// The screen on the phone has gone: whatever its buttons were pressed for
  /// went with it.
  void gone() {
    pressing.forEach(GestureBinding.instance.cancelPointer);
    pressing.clear();
  }

  /// The player pressed a button and it did something.
  void acted() => _acted = _start();

  /// A finger left the screen, wherever it was.
  void lifted() => _lifted = _start();

  /// A new screen is being built, the last one still on the screen.
  /// [byHand]: the player changed it on this phone, or never does (the end of
  /// a stage, however soon after their own tap); null: their last tap may have.
  /// [footStands]: whether its foot is up yet, asked after each frame; null,
  /// from the first (a sheet closing over it). A slow phone may show the old
  /// one half a second into a change that swaps them.
  void arrive({required bool? byHand, ValueGetter<bool>? footStands}) {
    // No button here to press by mistake; a half second still running is not
    // cut short by the screen between two that have one.
    if (feet.isEmpty) {
      _acted = null;
      return;
    }
    // A thumb beside the button was on its way to it too.
    _last = [
      for (final button in _buttons)
        if (button.hasSize && _inFoot(button))
          MatrixUtils.transformRect(
            button.getTransformTo(null),
            Offset.zero & button.size,
          ).inflate(Space.md),
    ];
    final arrival = ++_arrivals;
    final acted = _acted?.elapsed;
    final lifted = _lifted?.elapsed;
    _acted = null;
    _before.clear();
    _seen = null;
    _frame = null;
    _glass = null;
    _began = null;
    _beganFrame = null;
    _told = false;
    _own = byHand ?? (acted != null && acted < _answers);
    _sleeps = switch (_own) {
      false => Motion.footWakes,
      true when lifted != null && lifted < kDoubleTapTimeout =>
        kDoubleTapTimeout - lifted,
      // No finger was meant for a screen it landed before.
      true => Duration.zero,
    };
    // However long its first frames take to draw, its time starts after them.
    // In motion the first still shows the last screen alone.
    final binding = SchedulerBinding.instance;
    void drawn(Duration _) {
      if (arrival != _arrivals) return;
      if (_began == null) {
        _began = _start();
        _beganFrame = PlatformDispatcher.instance.frameData.frameNumber;
      }
      footStands?.call() ?? true
          ? _shown()
          : binding.addPostFrameCallback(drawn);
    }

    binding.addPostFrameCallback((now) {
      // A sheet closes over a screen that stands there already.
      footStands != null && binding.hasScheduledFrame
          ? binding.addPostFrameCallback(drawn)
          : drawn(now);
    });
  }

  void _shown() {
    _seen = _start();
    _frame = PlatformDispatcher.instance.frameData.frameNumber;
  }

  void _drawn(List<FrameTiming> frames) {
    tells = true;
    final began = _beganFrame;
    if (began != null && frames.last.frameNumber >= began) _told = true;
    final wanted = _frame;
    final seen = _seen;
    if (wanted == null || seen == null || _glass != null) return;
    for (final frame in frames) {
      if (frame.frameNumber < wanted) continue;
      // A browser that is behind leaves pictures out, and never tells of them:
      // the next one it draws is the first to show the screen. Nor does it
      // tell how long one waited for its turn: only when it was there.
      _glass = drawsBehind
          ? seen.elapsed - frames.last.after(frame)
          : frame.toGlass;
      return;
    }
  }

  bool get asleep {
    final sleeps = _sleeps;
    if (sleeps == null) return false;
    final seen = _seen;
    if (seen == null) return true;
    // What counts is when the finger landed on a picture that was there.
    final landed = seen.elapsed - _Fingers.late;
    if (landed >= _most) return false;
    final glass = _glass;
    final unseen =
        glass == null &&
        drawsBehind &&
        tells &&
        SchedulerBinding.instance.hasScheduledFrame;
    if (!_own) {
      return unseen || landed - (glass ?? Duration.zero) < sleeps;
    }
    final sinceChange = _began!.elapsed - _Fingers.late;
    if (sinceChange < sleeps) return true;
    // A browser that keeps up is not waited for.
    if (glass == null) return unseen && !_told && sinceChange >= _soon;
    // Answered soon and seen late is a long wait to the player too.
    final again = glass > _answers ? Motion.footWakes : Duration.zero;
    return landed < glass + again;
  }

  void drop(PointerDownEvent event) {
    _dropped = event.pointer;
    _letGo(event);
  }

  void _letGo(PointerDownEvent event) => _before
    ..removeWhere((press) => press.near(event.position))
    ..add(_LetGoPress(event));

  /// Whether a foot let [event]'s press go: whoever hears every touch on the
  /// screen asks this first (the foot hears it before they do).
  static bool dropped(PointerDownEvent event) => event.pointer == _dropped;
}

/// A press that was let go, until its own finger is off the glass: lifted, or
/// taken away by the phone.
class _LetGoPress {
  _LetGoPress(PointerDownEvent down) : at = down.position {
    GestureBinding.instance.pointerRouter.addRoute(down.pointer, _hears);
  }

  final Offset at;

  bool near(Offset other) => (at - other).distance <= Sizes.finger;

  /// Since its finger was heard to go, and how late that was heard.
  Stopwatch? _gone;
  var _late = Duration.zero;

  void _hears(PointerEvent event) {
    if (event is! PointerUpEvent && event is! PointerCancelEvent) return;
    GestureBinding.instance.pointerRouter.removeRoute(event.pointer, _hears);
    _gone = FootGuard._start();
    _late = _Fingers.lateOff;
  }

  /// The finger landing now comes as soon after it as a double tap's second.
  bool get justNow {
    final gone = _gone;
    return gone == null ||
        gone.elapsed + _late - _Fingers.late < kDoubleTapTimeout;
  }
}

extension on FrameTiming {
  Duration get toGlass => Duration(
    microseconds:
        timestampInMicroseconds(FramePhase.rasterFinish) -
        timestampInMicroseconds(FramePhase.buildFinish),
  );

  /// How long after [other] it was on the glass.
  Duration after(FrameTiming other) => Duration(
    microseconds:
        timestampInMicroseconds(FramePhase.rasterFinish) -
        other.timestampInMicroseconds(FramePhase.rasterFinish),
  );
}

/// How late the finger being handed over is: a phone busy drawing hands it
/// over when it is done. Read before its hit test, which is not told of it.
abstract final class _Fingers {
  /// Later than this is no finger but a clock gone wrong: the button answers.
  /// (A stuck phone has handed one over four seconds late.)
  static const _latest = Duration(seconds: 10);

  static var late = Duration.zero;

  /// The same of a finger that goes.
  static var lateOff = Duration.zero;

  static var _clock = FootGuard._start();

  /// What the clock that stamps fingers is ahead of [_clock]. A stamp is never
  /// later than the moment it is heard: the furthest came the soonest.
  static Duration? _ahead;

  static void Function(PointerDataPacket)? _next;

  static void forget() {
    _clock = FootGuard._start();
    _ahead = null;
  }

  static void listen() {
    forget();
    final phone = PlatformDispatcher.instance;
    final hears = phone.onPointerDataPacket;
    if (hears == null || hears == _hears) return;
    _next = hears;
    phone.onPointerDataPacket = _hears;
  }

  static void _hears(PointerDataPacket packet) {
    for (final finger in packet.data) {
      final ahead = finger.timeStamp - _clock.elapsed;
      final most = _ahead;
      if (most == null || most < ahead) _ahead = ahead;
      final behind = _ahead! - ahead;
      final by = behind < _latest ? behind : Duration.zero;
      switch (finger.change) {
        case PointerChange.down:
          late = by;
        case PointerChange.up || PointerChange.cancel:
          lateOff = by;
        case _:
      }
    }
    _next?.call(packet);
    late = lateOff = Duration.zero;
  }
}

/// Hands a screen's [guard] to its foot and the button in it.
class FootGuardScope extends InheritedWidget {
  const FootGuardScope({super.key, required this.guard, required super.child});

  final FootGuard guard;

  static FootGuard? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FootGuardScope>()?.guard;

  /// [tap], telling the guard that the player acted ([FootGuard.acted]).
  static VoidCallback? telling(BuildContext context, VoidCallback? tap) =>
      tap == null
      ? null
      : () {
          of(context)?.acted();
          tap();
        };

  @override
  bool updateShouldNotify(FootGuardScope old) => false;
}

/// A finger let go where it landed.
class LetGo extends BoxHitTestEntry {
  LetGo(super.target, super.localPosition);
}

/// Round a button that can be pressed by mistake: a finger that was on its way
/// to the last screen's button ([FootGuard.lastButton]) presses nothing in
/// [child]. Only its tap is taken from it: what lies round the button (a hold,
/// a scroll) has the finger as ever.
class ButtonMark extends SingleChildRenderObjectWidget {
  const ButtonMark({
    super.key,
    required this.guard,
    required this.takes,
    super.child,
  });

  final FootGuard? guard;

  /// It is a button a tap presses now.
  final bool takes;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderButtonMark(guard)..takes = takes;

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderButtonMark).takes = takes;
}

class _RenderButtonMark extends RenderProxyBox {
  _RenderButtonMark(this._guard);

  final FootGuard? _guard;
  var takes = false;

  /// Takes the tap, so that nothing round the button hears one either.
  late final _nothing = TapGestureRecognizer(debugOwner: this)..onTap = () {};

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _guard?._buttons.add(this);
  }

  @override
  void detach() {
    _guard?._buttons.remove(this);
    super.detach();
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final guard = _guard;
    if (!takes || guard == null || !guard.lastButton(localToGlobal(position))) {
      return super.hitTest(result, position: position);
    }
    if (!super.hitTest(BoxHitTestResult(), position: position)) return false;
    result.add(LetGo(this, position));
    return true;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (entry is! LetGo || event is! PointerDownEvent) return;
    _guard?._letGo(event);
    _nothing.addPointer(event);
  }

  @override
  void dispose() {
    _nothing.dispose();
    super.dispose();
  }
}
