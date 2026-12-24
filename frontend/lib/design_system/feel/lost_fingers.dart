import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Lets go of every finger the page may have lost: those still down when it
/// goes to the back, and those down before it lost its focus once it has it
/// again.
///
/// A phone whose page is put away under a finger may never hand over the
/// lift. Whatever that finger was on then waits for it for good: a held card
/// took no later finger until it was drawn anew, a button stayed down. Here
/// each such finger is cancelled, as the phone's own cancel would be, for
/// everything it was on at once. A lift that does come later finds nothing.
class LostFingers extends StatefulWidget {
  const LostFingers({required this.child, super.key});

  final Widget child;

  /// Lets go of every finger down now, wherever it is: what it was on is
  /// going out of reach (`Upright`).
  static void letGoAll(BuildContext context) {
    final state = context.findAncestorStateOfType<_LostFingersState>();
    state?._letGo(state._down);
  }

  @override
  State<LostFingers> createState() => _LostFingersState();
}

class _LostFingersState extends State<LostFingers> with WidgetsBindingObserver {
  final _down = <int>{};

  /// Those down as the page lost its focus. A finger that lands after it is
  /// the tap that brings the focus back: it is kept.
  var _before = const <int>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_seen);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_seen);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _seen(PointerEvent event) {
    if (event is PointerDownEvent) {
      _down.add(event.pointer);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _down.remove(event.pointer);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
        _before = {..._before, ..._down};
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _letGo(_down);
      case AppLifecycleState.resumed:
        _letGo(_before);
        _before = const {};
    }
  }

  void _letGo(Set<int> fingers) => fingers
      .intersection(_down)
      .forEach(GestureBinding.instance.cancelPointer);

  @override
  Widget build(BuildContext context) => widget.child;
}
