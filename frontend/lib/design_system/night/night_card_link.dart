import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../feel/leaving.dart';
import '../primitives/finger_hold.dart';
import '../primitives/hold_to_reveal.dart';

/// The night board's open card, as it is taken over by the talk: where it is
/// drawn ([face]), and that the talk draws it now ([taken]).
class NightCardLink {
  final face = GlobalKey();
  final taken = ValueNotifier(false);

  /// The talk has come and does not draw the card (it still loads, or a key
  /// opened it): it goes out with the board ([OwnCardAtDawn]).
  final stays = ValueNotifier(false);

  /// The own card shows, told in the same frame: one that opens under a finger
  /// as the talk comes is taken over like any other.
  bool get up => _up;
  var _up = false;

  /// The app went out of sight: told here too, since a cut board is gone
  /// before it can say its card closed.
  void appLeft() {
    shows(false);
    finger.noHold();
  }

  void shows(bool shown) {
    _up = shown;
    if (shown) finger.opened();
  }

  /// Where "You" lies, once a finger was on it: as the talk comes, one there
  /// is still meant for the card it opened.
  var own = Rect.zero;

  /// The finger on the own card, told past the board's own end.
  final finger = NightFinger();

  Rect? get place => rectOf(face);
}

/// Where [key] lies on the screen. [whole]: its own box, whatever is done to it.
Rect? rectOf(GlobalKey key, {bool whole = false}) {
  final box = key.currentContext?.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  if (whole) return Offset.zero & box.size;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// The own card on the board: open as the talk comes, it alone does not close
/// as its screen goes ([LeavingScope]), so that it stays under the finger,
/// until an early one puts it away ([NightFinger.early]).
/// Shut, it opens no more: a hold already begun is the talk's ([HoldToCome]).
class OwnCardAtDawn extends StatelessWidget {
  const OwnCardAtDawn({super.key, required this.link, required this.child});

  final NightCardLink? link;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([link?.stays, link?.finger]),
    builder: (context, child) {
      final link = this.link;
      final stays =
          link != null && link.stays.value && link.up && !link.finger.putAway;
      return LeavingScope(
        leaving: LeavingScope.of(context) && !stays,
        child: child!,
      );
    },
    child: child,
  );
}

/// The finger on the own card, by its pointer; null when none is.
class NightFinger extends ValueNotifier<int?> {
  NightFinger() : super(null);

  /// Where it came down, on the screen.
  Offset get at => _at;
  var _at = Offset.zero;

  /// A hold may still come of it: it has not lifted or slid off, and no card
  /// has opened under it.
  bool get mayHold => value != null && _mayHold;
  var _mayHold = false;

  /// That hold is reached ([LiftFirst]), counted from its own landing.
  bool get holds => mayHold && _holds;
  var _holds = false;
  late final _lift = LiftFirst(() {
    _holds = true;
    notifyListeners();
  });

  /// The talk asks for the hold now ([HoldToCome]): one reached while the talk
  /// still loaded is asked for again, since the finger may have lifted since.
  void asked() {
    _holds = false;
    if (mayHold) _lift.again();
  }

  void _holdsNoMore() {
    _mayHold = _holds = false;
    _lift.cancel();
  }

  /// No hold comes of the finger that is down: the app is left, or another
  /// opens My night.
  void noHold() {
    if (!_mayHold) return;
    _holdsNoMore();
    notifyListeners();
  }

  /// The talk came before the night had shown the finger its card: what opens
  /// under it goes as it lifts, however soon.
  var _late = false;

  void comesLate() => _late = value != null;

  var _landed = Duration.zero;
  var _onOpen = false;
  var _told = false;

  /// The last one put the card away as it lifted: it had held it, or came
  /// down on one already open. Any other was a tap, whose card is read. By
  /// the finger's own clock, as [HoldToReveal] tells the two apart.
  bool get putAway => _putAway;
  var _putAway = false;

  /// A card opened: under the finger, or by none (a key, a screen reader).
  void opened() {
    _holdsNoMore();
    if (value == null) _putAway = false;
  }

  /// The night's result came up by itself, perhaps under a finger that held
  /// the card: that finger's lift leaves it to be read.
  void told() {
    _told = true;
    _holdsNoMore();
    _putAway = false;
  }

  void down(PointerDownEvent event, {required bool open}) {
    if (value == null) _lands(event, open: open);
  }

  /// One that lands on the open card while the talk loads decides from now on,
  /// whatever finger was there. It keeps the card, and its lift puts it away
  /// unless the card was [told].
  void early(PointerDownEvent event, {required bool told}) {
    if (value case final before?) {
      GestureBinding.instance.pointerRouter.removeRoute(before, _moves);
    }
    _lands(event, open: true);
    _told = told;
  }

  void _lands(PointerDownEvent event, {required bool open}) {
    _landed = event.timeStamp;
    _onOpen = open;
    _told = false;
    _putAway = false;
    _at = event.position;
    _holdsNoMore();
    _mayHold = !open;
    if (_mayHold) _lift.wait(HoldToReveal.holdDelay);
    _late = false;
    GestureBinding.instance.pointerRouter.addRoute(event.pointer, _moves);
    value = event.pointer;
  }

  /// Slid as far as ends a press ([FingerTimedLongPress]). An [early] one's
  /// end is heard here alone.
  void _moves(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      return up(event);
    }
    if ((event.position - _at).distance > kTouchSlop) noHold();
  }

  void up(PointerEvent event) {
    if (value != event.pointer) return;
    GestureBinding.instance.pointerRouter.removeRoute(event.pointer, _moves);
    _holdsNoMore();
    final lasted = fingerTime(_landed, event.timeStamp);
    _putAway =
        !_told &&
        (_late ||
            _onOpen ||
            lasted == Duration.zero ||
            lasted >= HoldToReveal.slowTap);
    value = null;
  }
}

/// The hold of a [finger] that came down on the own card just before its board
/// went: [ends] says, once, whether it was reached.
class HoldToCome {
  HoldToCome(this.finger, this.ends) {
    finger
      ..addListener(_told)
      ..asked();
    _gone = Timer(Duration.zero, _told);
  }

  final NightFinger finger;
  final ValueChanged<bool> ends;

  /// Says, once the talk is built, that the finger lifted before it was.
  late final Timer _gone;

  void _told() {
    if (finger.mayHold && !finger.holds) return;
    cancel();
    ends(finger.holds);
  }

  void cancel() {
    finger.removeListener(_told);
    _gone.cancel();
  }
}
