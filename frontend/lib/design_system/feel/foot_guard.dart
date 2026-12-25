import 'dart:ui'
    show
        FramePhase,
        FrameTiming,
        PlatformDispatcher,
        PointerChange,
        PointerDataPacket;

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
/// As long, no tap presses anything of the arriving screen where the last one's
/// foot was ([ButtonMark]): a finger on its way to Ready ticked the centre card
/// that came in its place. A hold and a scroll are nobody's mistake.
/// The rest of the screen answers from the first frame, and so does all of it
/// after a screen that had no foot, once a half second begun is over.
///
/// And a press whose finger is still down as its screen goes does nothing on
/// its lift, wherever on that screen it was ([gone]). Only a press: a hold
/// that has the finger keeps it, and so does a sheet over both screens.
///
/// A turn that opens ([turned]) is no new screen, or not only one: a card it
/// would tick takes no tap that lands within [Motion.turnWakes] of the first
/// frame that shows the turn, nor one from before it ([ButtonMark.turn]).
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

  FootGuard() {
    _Fingers.listen();
    SchedulerBinding.instance.addTimingsCallback(_drawn);
    WidgetsBinding.instance.addObserver(this);
  }

  void dispose() {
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
  Stopwatch? _seen;
  Duration? _sleeps;

  /// The first frame that shows the arriving screen, and how long after it was
  /// built the phone had it on the glass.
  int? _frame;
  var _glass = Duration.zero;
  var _arrivals = 0;
  static int? _dropped;

  static Stopwatch _start() =>
      GestureBinding.instance.samplingClock.stopwatch()..start();

  /// Where the last screen's foot lay as it went.
  var _last = const <Rect>[];

  /// Whether a finger landing [at] was on its way to the foot that has just
  /// gone.
  bool lastFoot(Offset at) => asleep && _last.any((foot) => foot.contains(at));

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
  void arrive({required bool? byHand}) {
    // No button here to press by mistake; a half second still running is not
    // cut short by the screen between two that have one.
    if (feet.isEmpty) {
      _acted = null;
      return;
    }
    // A thumb beside the button was on its way to it too.
    _last = [
      for (final foot in feet)
        if (foot.hasSize)
          MatrixUtils.transformRect(
            foot.getTransformTo(null),
            Offset.zero & foot.size,
          ).inflate(Space.md),
    ];
    final arrival = ++_arrivals;
    final acted = _acted?.elapsed;
    final lifted = _lifted?.elapsed;
    _acted = null;
    _seen = null;
    _frame = null;
    _glass = Duration.zero;
    final own = byHand ?? (acted != null && acted < _answers);
    _sleeps = switch (own) {
      false => Motion.footWakes,
      true when lifted != null && lifted < kDoubleTapTimeout =>
        kDoubleTapTimeout - lifted,
      // No finger was meant for a screen it landed before.
      true => Duration.zero,
    };
    // However long its first frames take to draw, its time starts after them.
    // In motion the first still shows the last screen alone.
    final binding = SchedulerBinding.instance;
    binding.addPostFrameCallback((_) {
      if (!binding.hasScheduledFrame) return _shown(arrival);
      binding.addPostFrameCallback((_) => _shown(arrival));
    });
  }

  void _shown(int arrival) {
    if (arrival != _arrivals) return;
    _seen = _start();
    _turn = Duration.zero;
    _frame = _turnFrame = PlatformDispatcher.instance.frameData.frameNumber;
  }

  /// The turns opened here, when on [_seen] the last was first shown (null:
  /// not yet), and that frame's way to the glass.
  var _turns = 0;
  Duration? _turn;
  int? _turnFrame;
  var _turnGlass = Duration.zero;

  /// The board shows another turn from the frame being built.
  void turned() {
    final turn = ++_turns;
    _turn = null;
    _turnGlass = Duration.zero;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      // With a screen on its way in, it is seen when that is ([_shown]).
      if (turn != _turns || (_seen == null && _sleeps != null)) return;
      _turn = (_seen ??= _start()).elapsed;
      _turnFrame = PlatformDispatcher.instance.frameData.frameNumber;
    });
  }

  /// Whether a finger landing now was on its way before the turn was there.
  bool get turning {
    final turn = _turn;
    final seen = _seen;
    if (_turns == 0) return false;
    if (turn == null || seen == null) return true;
    return seen.elapsed - turn - _turnGlass - _Fingers.late < Motion.turnWakes;
  }

  void _drawn(List<FrameTiming> frames) {
    for (final frame in frames) {
      if (frame.frameNumber == _frame) _glass = frame.toGlass;
      if (frame.frameNumber == _turnFrame) _turnGlass = frame.toGlass;
    }
  }

  bool get asleep {
    final sleeps = _sleeps;
    if (sleeps == null) return false;
    final seen = _seen;
    // What counts is when the finger landed on a picture that was there.
    return seen == null || seen.elapsed - _glass - _Fingers.late < sleeps;
  }

  void drop(PointerDownEvent event) => _dropped = event.pointer;

  /// Whether a foot let [event]'s press go: whoever hears every touch on the
  /// screen asks this first (the foot hears it before they do).
  static bool dropped(PointerDownEvent event) => event.pointer == _dropped;
}

extension on FrameTiming {
  Duration get toGlass => Duration(
    microseconds:
        timestampInMicroseconds(FramePhase.rasterFinish) -
        timestampInMicroseconds(FramePhase.buildFinish),
  );
}

/// How late the finger being handed over is: a phone busy drawing hands it
/// over when it is done. Read before its hit test, which is not told of it.
abstract final class _Fingers {
  /// Later than this is no finger but a clock gone wrong: the button answers.
  /// (A stuck phone has handed one over four seconds late.)
  static const _latest = Duration(seconds: 10);

  static var late = Duration.zero;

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
      if (finger.change != PointerChange.down) continue;
      final behind = _ahead! - ahead;
      late = behind < _latest ? behind : Duration.zero;
    }
    _next?.call(packet);
    late = Duration.zero;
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
/// to the last screen's foot ([FootGuard.lastFoot]) presses nothing in
/// [child]. Only its tap is taken from it: what lies round the button (a hold,
/// a scroll) has the finger as ever.
///
/// [turn]: round a card, for the other reason a tap is let go ([FootGuard.turned]).
/// A finger already down as the turn opens loses its tap as it lifts.
class ButtonMark extends SingleChildRenderObjectWidget {
  const ButtonMark({
    super.key,
    required this.guard,
    required this.takes,
    this.turn = false,
    super.child,
  });

  final FootGuard? guard;
  final bool turn;

  /// It is a button a tap presses now.
  final bool takes;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderButtonMark(guard, turn: turn)..takes = takes;

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderButtonMark).takes = takes;
}

class _RenderButtonMark extends RenderProxyBox {
  _RenderButtonMark(this._guard, {required this.turn});

  final FootGuard? _guard;
  final bool turn;
  var takes = false;

  /// Takes the tap, so that nothing round the button hears one either.
  late final _nothing = _Nothing(debugOwner: this)..onTap = () {};

  /// The fingers down here, each with the turn it landed in.
  final _landed = <int, int>{};

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final guard = _guard;
    if (!takes ||
        guard == null ||
        !(turn
            ? guard.turning
            : guard.asleep && guard.lastFoot(localToGlobal(position)))) {
      return super.hitTest(result, position: position);
    }
    if (!super.hitTest(BoxHitTestResult(), position: position)) return false;
    result.add(LetGo(this, position));
    return true;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    final guard = _guard;
    if (event is PointerDownEvent &&
        (entry is LetGo || turn && guard != null)) {
      _nothing.addPointer(event);
      if (entry is! LetGo) _landed[event.pointer] = guard!._turns;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      final landed = _landed.remove(event.pointer);
      // The lift is heard here before any tap: this one's is taken.
      if (takes && landed != null && landed != guard!._turns) _nothing.take();
    }
  }

  @override
  void dispose() {
    _nothing.dispose();
    super.dispose();
  }
}

/// A tap that does nothing, and can take the finger's from who would have it.
class _Nothing extends TapGestureRecognizer {
  _Nothing({super.debugOwner});

  void take() => resolve(GestureDisposition.accepted);
}
