import 'package:flutter/gestures.dart';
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
/// [Motion.footWakes] of its first drawn frame. After the player's own tap
/// it answers at once, but for the second half of a double tap. A press let
/// go does nothing at all: it shows no press and does not settle the change.
/// Everything else on the screen answers from the first frame, and so does
/// the foot after a screen that had none, once a half second begun is over.
///
/// Told of a new screen by `SceneSwitcher`, asked by the foot itself where a
/// finger lands: nothing is rebuilt or drawn for it. A screen reader and the
/// keyboard aim at a named button, never at a place: they are not held back.
class FootGuard {
  /// How soon a change follows the tap that made it, at the most: the tap's
  /// own way to the server and back.
  static const _answers = Duration(seconds: 2);

  /// The feet on the screen now.
  var feet = 0;

  Stopwatch? _acted;
  Stopwatch? _lifted;
  Stopwatch? _seen;
  Duration? _sleeps;
  var _arrivals = 0;
  static int? _dropped;

  static Stopwatch _start() =>
      GestureBinding.instance.samplingClock.stopwatch()..start();

  /// The player pressed a button and it did something.
  void acted() => _acted = _start();

  /// A finger left the screen, wherever it was.
  void lifted() => _lifted = _start();

  /// A new screen is being built, the last one still on the screen.
  /// [byHand]: the player changed it on this phone, or never does (the end of
  /// a night or a vote, however soon after their own tap); null: their last tap may have.
  void arrive({required bool? byHand}) {
    // No button here to press by mistake; a half second still running is not
    // cut short by the screen between two that have one.
    if (feet == 0) {
      _acted = null;
      return;
    }
    final arrival = ++_arrivals;
    final acted = _acted?.elapsed;
    final lifted = _lifted?.elapsed;
    _acted = null;
    _seen = null;
    final own = byHand ?? (acted != null && acted < _answers);
    _sleeps = switch (own) {
      false => Motion.footWakes,
      true when lifted != null && lifted < kDoubleTapTimeout =>
        kDoubleTapTimeout - lifted,
      true => null,
    };
    if (_sleeps == null) return;
    // However long its first frame takes to draw, its time starts after it.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (arrival == _arrivals) _seen = _start();
    });
  }

  bool get asleep {
    final sleeps = _sleeps;
    if (sleeps == null) return false;
    final seen = _seen;
    if (seen == null || seen.elapsed < sleeps) return true;
    _sleeps = null;
    return false;
  }

  void drop(PointerDownEvent event) => _dropped = event.pointer;

  /// Whether a foot let [event]'s press go: whoever hears every touch on the
  /// screen asks this first (the foot hears it before they do).
  static bool dropped(PointerDownEvent event) => event.pointer == _dropped;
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
