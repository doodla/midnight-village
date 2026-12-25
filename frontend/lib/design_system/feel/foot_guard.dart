import 'dart:async' show Timer;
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
    _arrivals++;
    _turns++;
    _asks?.cancel();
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
  /// built the phone had it on the glass; null, it was not told of it yet.
  int? _frame;
  Duration? _glass;

  /// A browser draws behind the app, seconds behind on a slow phone, and says
  /// of each picture when it is there: until it does, nobody has seen it.
  @visibleForTesting
  static var drawsBehind = kIsWeb;

  /// Longer than this no browser is waited for, though it told of others.
  static const _noWord = Duration(seconds: 2);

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
    _asks?.cancel();
    _seen = null;
    _frame = _turnFrame = null;
    _glass = _turnGlass = null;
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
    _askForWord();
  }

  /// The turns opened here, when on [_seen] the last was first shown (null:
  /// not yet), and that frame's way to the glass, as [_frame] and [_glass].
  var _turns = 0;
  Duration? _turn;
  int? _turnFrame;
  Duration? _turnGlass;

  /// The board shows another turn from the frame being built.
  void turned() {
    final turn = ++_turns;
    _turn = null;
    _turnFrame = null;
    _turnGlass = null;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      // With a screen on its way in, it is seen when that is ([_shown]).
      if (turn != _turns || (_seen == null && _sleeps != null)) return;
      _turn = (_seen ??= _start()).elapsed;
      _turnFrame = PlatformDispatcher.instance.frameData.frameNumber;
      _askForWord();
    });
  }

  /// Whether a finger landing now was on its way before the turn was there.
  bool get turning {
    final turn = _turn;
    final seen = _seen;
    if (_turns == 0) return false;
    if (turn == null || seen == null) return true;
    final landed = seen.elapsed - turn - _Fingers.late;
    if (_noWordYet(_turnGlass, landed)) return true;
    return landed - (_turnGlass ?? Duration.zero) < Motion.turnWakes;
  }

  /// Whether a finger that [landed] so long after a picture was worked out may
  /// have come before it was there: the browser has not told of it.
  static bool _noWordYet(Duration? glass, Duration landed) =>
      glass == null && drawsBehind && tells && landed < _noWord;

  /// The browser tells of its pictures in batches, and a batch goes out only
  /// with a later one.
  Timer? _asks;

  void _askForWord() {
    if (!drawsBehind) return;
    _asks?.cancel();
    _asks = Timer.periodic(
      const Duration(milliseconds: 50),
      (asks) =>
          _waits(_frame, _glass, Duration.zero) ||
              _waits(_turnFrame, _turnGlass, _turn)
          ? SchedulerBinding.instance.scheduleFrame()
          : asks.cancel(),
    );
  }

  bool _waits(int? frame, Duration? glass, Duration? shown) {
    final seen = _seen;
    return frame != null &&
        glass == null &&
        seen != null &&
        shown != null &&
        seen.elapsed - shown <= _noWord;
  }

  void _drawn(List<FrameTiming> frames) {
    tells = true;
    _glass ??= _toGlass(frames, _frame, Duration.zero);
    _turnGlass ??= _toGlass(frames, _turnFrame, _turn);
  }

  /// How long after [shown], on [_seen], the phone had frame [wanted] on the
  /// glass; null while [frames] do not say.
  Duration? _toGlass(List<FrameTiming> frames, int? wanted, Duration? shown) {
    final seen = _seen;
    if (wanted == null || seen == null || shown == null) return null;
    for (final frame in frames) {
      if (frame.frameNumber < wanted) continue;
      // A browser that is behind leaves pictures out, and never tells of them:
      // the next one it draws is the first to show the screen. Nor does it
      // tell how long one waited for its turn: only when it was there.
      return drawsBehind
          ? seen.elapsed - shown - frames.last.after(frame)
          : frame.toGlass;
    }
    return null;
  }

  bool get asleep {
    final sleeps = _sleeps;
    if (sleeps == null) return false;
    final seen = _seen;
    if (seen == null) return true;
    // What counts is when the finger landed on a picture that was there.
    final landed = seen.elapsed - _Fingers.late;
    final glass = _glass;
    if (_noWordYet(glass, landed)) {
      // After the player's own tap a browser that keeps up is not waited for.
      return landed < sleeps || landed >= _soon || sleeps == Motion.footWakes;
    }
    return landed - (glass ?? Duration.zero) < sleeps;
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
