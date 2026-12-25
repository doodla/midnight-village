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

  void shows(bool shown) {
    _up = shown;
    if (shown) finger.opened();
  }

  /// The finger on the own card, told past the board's own end.
  final finger = NightFinger();

  Rect? get place {
    final box = face.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }
}

/// The own card on the board: open as the talk comes, it alone does not close
/// as its screen goes ([LeavingScope]), so that it stays under the finger.
/// Shut, it opens no more.
class OwnCardAtDawn extends StatelessWidget {
  const OwnCardAtDawn({super.key, required this.link, required this.child});

  final NightCardLink? link;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([link?.stays]),
    builder: (context, child) {
      final stays = link != null && link!.stays.value && link!.up;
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
