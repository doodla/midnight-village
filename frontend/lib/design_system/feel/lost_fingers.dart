import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Lets go of every finger still down when the page loses focus or goes
/// to the back.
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
    state?._letGo();
  }

  @override
  State<LostFingers> createState() => _LostFingersState();
}

class _LostFingersState extends State<LostFingers> with WidgetsBindingObserver {
  final _down = <int>{};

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
    // An inactive page can still draw a hold whose timer is about to fire.
    // Cancel now. A new finger that brings focus back keeps its gesture.
    if (state != AppLifecycleState.resumed) _letGo();
  }

  void _letGo() {
    _down.forEach(GestureBinding.instance.cancelPointer);
    _down.clear();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
