import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Round a button whose next tap undoes the last one (08's ready): a double
/// tap is one tap, and so are three in a row. A press with its finger down
/// within [kDoubleTapTimeout] of the last one's, taken or not, taps nothing in
/// [child], whatever button stands there by then; any other does, at once. Nothing
/// waits: the times are the fingers' own, and touches that carry none, or all
/// the same one, cannot be told apart, so each of them is a tap. The press is
/// drawn as any other, and a keyboard's or a screen reader's tap is not a
/// finger's.
class DoublePressOnce extends StatelessWidget {
  const DoublePressOnce({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    excludeFromSemantics: true,
    gestures: {
      _QuickPress: GestureRecognizerFactoryWithHandlers<_QuickPress>(
        _QuickPress.new,
        (_) {},
      ),
    },
    child: child,
  );
}

/// Takes a press that came too soon for itself, so the tap under it is cancelled.
class _QuickPress extends EagerGestureRecognizer {
  Duration? _last;

  @override
  bool isPointerAllowed(PointerDownEvent event) {
    final last = _last;
    final now = event.timeStamp;
    _last = now;
    return last != null &&
        now != last &&
        now != Duration.zero &&
        (now - last).abs() < kDoubleTapTimeout &&
        super.isPointerAllowed(event);
  }
}
