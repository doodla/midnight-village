import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Round a button whose next tap undoes the last one (08's ready): a double
/// tap is one tap. The second press of it, its finger down within
/// [kDoubleTapTimeout] of the first one's, taps nothing in [child], whatever
/// button stands there by then; every later press does, at once. Nothing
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
      _SecondPress: GestureRecognizerFactoryWithHandlers<_SecondPress>(
        _SecondPress.new,
        (_) {},
      ),
    },
    child: child,
  );
}

/// Takes the second press for itself, so the tap under it is cancelled.
class _SecondPress extends EagerGestureRecognizer {
  Duration? _first;

  @override
  bool isPointerAllowed(PointerDownEvent event) {
    final first = _first;
    final now = event.timeStamp;
    if (first != null &&
        now != first &&
        now != Duration.zero &&
        (now - first).abs() < kDoubleTapTimeout) {
      return super.isPointerAllowed(event);
    }
    _first = now;
    return false;
  }
}
