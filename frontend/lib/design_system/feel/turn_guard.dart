part of 'foot_guard.dart';

/// Keeps a tap from before a turn off the cards of its board: a finger that
/// held the own card, or tapped cards idly, would tick one as a turn opens.
///
/// A card ([CardMark]) takes no tap that lands within [Motion.turnWakes] of
/// the first picture that shows the turn, nor one from before it, however late
/// it lifts. A hold and a scroll answer at once, and so do a screen reader and
/// the board's button. Nothing waits for it, and nothing looks shut.
///
/// Its clock is the fingers' own ([FootGuard]), which tells it of each picture
/// the phone has drawn; `SceneSwitcher` tells it of each screen on its way in.
/// A sheet that closes over the board opens no turn.
class TurnGuard {
  /// The turns opened here.
  var _turns = 0;

  /// A screen is on its way in, its first frame not built yet.
  var _coming = false;
  var _screens = 0;

  /// Since the first frame that shows the turn; that frame, and how long after
  /// it was built the phone had it on the glass (null, not told of it yet).
  Stopwatch? _seen;
  int? _frame;
  Duration? _glass;

  /// The browser tells of its pictures in batches, and a batch goes out only
  /// with a later one.
  Timer? _asks;

  /// The board shows another turn from the frame being built.
  void opens() {
    final turn = ++_turns;
    _forget();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      // With a screen on its way in, it is seen when that is.
      if (turn == _turns && !_coming) _shown();
    });
  }

  /// A new screen is being built, the last one still on the screen.
  void arrives() {
    final screen = ++_screens;
    _coming = true;
    _forget();
    void there(Duration _) {
      if (screen != _screens) return;
      _coming = false;
      if (_turns > 0) _shown();
    }

    // In motion the first frame still shows the last screen alone.
    final binding = SchedulerBinding.instance;
    binding.addPostFrameCallback(
      (now) => binding.hasScheduledFrame
          ? binding.addPostFrameCallback(there)
          : there(now),
    );
  }

  void _dispose() {
    _turns++;
    _screens++;
    _forget();
  }

  void _forget() {
    _asks?.cancel();
    _seen = null;
    _frame = null;
    _glass = null;
  }

  void _shown() {
    _forget();
    final seen = _seen = FootGuard._start();
    _frame = PlatformDispatcher.instance.frameData.frameNumber;
    debugPrint(
      'GUARD turn $_turns built, '
      'clock ${DateTime.now().millisecondsSinceEpoch}',
    );
    if (!FootGuard.drawsBehind) return;
    _asks = Timer.periodic(
      const Duration(milliseconds: 50),
      (asks) => _glass != null || seen.elapsed > FootGuard._noWord
          ? asks.cancel()
          : SchedulerBinding.instance.scheduleFrame(),
    );
  }

  void _drawn(List<FrameTiming> frames) {
    final wanted = _frame;
    final seen = _seen;
    if (wanted == null || seen == null || _glass != null) return;
    for (final frame in frames) {
      if (frame.frameNumber < wanted) continue;
      // A browser that is behind leaves pictures out, and never tells of them:
      // the next one it draws is the first to show the turn. Nor does it tell
      // how long one waited to be drawn: only when it was there.
      _glass = FootGuard.drawsBehind
          ? seen.elapsed - frames.last.after(frame)
          : frame.toGlass;
      debugPrint(
        'GUARD turn $_turns word ${seen.elapsed.inMilliseconds} ms after '
        'built, on the glass at ${_glass!.inMilliseconds} ms, '
        'frame ${frame.frameNumber - wanted} later, '
        'clock ${DateTime.now().millisecondsSinceEpoch}',
      );
      return;
    }
  }

  /// For the film: what became of a finger on a card, and how long after the
  /// turn's first picture it landed.
  void _tells(String what) {
    final seen = _seen;
    final landed = seen == null ? null : seen.elapsed - _Fingers.late;
    final glass = _glass;
    final since = landed == null
        ? 'before the turn was built'
        : glass == null
        ? '${landed.inMilliseconds} ms after built, no word of a picture yet'
        : '${(landed - glass).inMilliseconds} ms after the first picture';
    debugPrint(
      'GUARD turn $_turns card $what, $since, '
      'clock ${DateTime.now().millisecondsSinceEpoch}',
    );
  }

  /// Whether a finger landing now was on its way before the turn was there.
  bool get early {
    if (_turns == 0) return false;
    final seen = _seen;
    if (seen == null) return true;
    final landed = seen.elapsed - _Fingers.late;
    final glass = _glass;
    if (glass == null && FootGuard.drawsBehind && FootGuard.tells) {
      return landed < FootGuard._noWord;
    }
    return landed - (glass ?? Duration.zero) < Motion.turnWakes;
  }
}

/// Round a card a tap ticks: one from before its turn ([TurnGuard]) does
/// nothing. Only the tap is taken: what lies round the card (a hold, a scroll)
/// has the finger as ever.
class CardMark extends SingleChildRenderObjectWidget {
  const CardMark({
    super.key,
    required this.guard,
    required this.takes,
    super.child,
  });

  final FootGuard? guard;

  /// A tap ticks the card now.
  final bool takes;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCardMark(guard?.turn)..takes = takes;

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderCardMark).takes = takes;
}

class _RenderCardMark extends RenderProxyBox {
  _RenderCardMark(this._guard);

  final TurnGuard? _guard;
  var takes = false;

  late final _nothing = _Nothing(debugOwner: this)..onTap = () {};

  /// The fingers down here, each with the turn it landed in.
  final _landed = <int, int>{};

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!takes || !(_guard?.early ?? false)) {
      return super.hitTest(result, position: position);
    }
    if (!super.hitTest(BoxHitTestResult(), position: position)) return false;
    result.add(_Early(this, position));
    return true;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    final guard = _guard;
    if (guard == null) return;
    if (event is PointerDownEvent) {
      _nothing.addPointer(event);
      if (takes) guard._tells(entry is _Early ? 'let go' : 'taken');
      if (entry is! _Early) _landed[event.pointer] = guard._turns;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      final landed = _landed.remove(event.pointer);
      // The lift is heard here before any tap: this one's is taken.
      if (takes && landed != null && landed != guard._turns) {
        guard._tells('let go at its lift, down since the turn before');
        _nothing.take(event.pointer);
      }
    }
  }

  @override
  void dispose() {
    _nothing.dispose();
    super.dispose();
  }
}

/// A finger that landed too early for the card.
class _Early extends BoxHitTestEntry {
  _Early(super.target, super.localPosition);
}

/// A tap that does nothing, and can take the finger's from who would have it.
class _Nothing extends TapGestureRecognizer {
  _Nothing({super.debugOwner});

  /// Only [pointer]'s: another finger here may be holding or scrolling.
  void take(int pointer) =>
      resolvePointer(pointer, GestureDisposition.accepted);
}
