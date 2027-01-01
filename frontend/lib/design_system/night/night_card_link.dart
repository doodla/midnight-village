import 'package:flutter/widgets.dart';

import '../primitives/finger_hold.dart';
import '../primitives/hold_to_reveal.dart';

/// The night board's open card, as it is taken over by the talk: where it is
/// drawn ([face]), and that the talk draws it now ([taken]).
class NightCardLink {
  final face = GlobalKey();
  final taken = ValueNotifier(false);

  /// The finger on the own card, told past the board's own end.
  final finger = NightFinger();

  Rect? get place {
    final box = face.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }
}

/// The finger on the own card, by its pointer; null when none is.
class NightFinger extends ValueNotifier<int?> {
  NightFinger() : super(null);

  var _landed = Duration.zero;
  var _onOpen = false;
  var _told = false;

  /// The last one put the card away as it lifted: it had held it, or came
  /// down on one already open. Any other was a tap, whose card is read. By
  /// the finger's own clock, as [HoldToReveal] tells the two apart.
  bool get putAway => _putAway;
  var _putAway = false;

  /// A card opened by no finger (a key, a screen reader).
  void opened() {
    if (value == null) _putAway = false;
  }

  /// The night's result came up by itself, perhaps under a finger that held
  /// the card: that finger's lift leaves it to be read.
  void told() {
    _told = true;
    _putAway = false;
  }

  void down(PointerDownEvent event, {required bool open}) {
    if (value != null) return;
    _landed = event.timeStamp;
    _onOpen = open;
    _told = false;
    _putAway = false;
    value = event.pointer;
  }

  void up(PointerEvent event) {
    if (value != event.pointer) return;
    final lasted = fingerTime(_landed, event.timeStamp);
    _putAway =
        !_told &&
        (_onOpen || lasted == Duration.zero || lasted >= HoldToReveal.slowTap);
    value = null;
  }
}
