import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Lets go of every finger still down when the page goes to the back.
///
/// A phone whose page is put away under a finger may never hand over the
/// lift. Whatever that finger was on then waits for it for good: a held card
/// took no later finger until it was drawn anew, a button stayed down. Here
/// each such finger is cancelled, as the phone's own cancel would be, for
/// everything it was on at once. A lift that does come later finds nothing.
class LostFingers extends StatefulWidget {
  const LostFingers({required this.child, super.key});

  final Widget child;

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
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _down.toList().forEach(GestureBinding.instance.cancelPointer);
      // A page only out of focus (a notification over it) still gets its lift.
      case AppLifecycleState.inactive:
      case AppLifecycleState.resumed:
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
