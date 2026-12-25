import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The keyboard's focus and its keys for a button (`PrimaryButton`, the night's
/// "Go on"), round everything that is built anew when the button changes (the
/// ink under it takes only the finger): the focus stays while a tap is on its
/// way ([held]), and after the answer where the button can be tapped again. A
/// key held down is one tap, like a finger.
class ButtonKeys extends StatelessWidget {
  const ButtonKeys({
    super.key,
    required this.onTap,
    required this.held,
    required this.onFocus,
    required this.child,
  });

  final VoidCallback? onTap;
  final bool held;
  final ValueChanged<bool> onFocus;
  final Widget child;

  static final _keys = {
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
  };

  static KeyEventResult _once(FocusNode _, KeyEvent event) =>
      event is KeyRepeatEvent && _keys.contains(event.logicalKey)
      ? KeyEventResult.handled
      : KeyEventResult.ignored;

  @override
  Widget build(BuildContext context) {
    final press = CallbackAction<Intent>(
      onInvoke: (_) {
        onTap?.call();
        return null;
      },
    );
    return Actions(
      actions: {ActivateIntent: press, ButtonActivateIntent: press},
      child: Focus(
        canRequestFocus: onTap != null || held,
        onFocusChange: onFocus,
        onKeyEvent: _once,
        child: child,
      ),
    );
  }
}

/// The focus on a plain screen's button, which has no paper to lift or light.
class PlainFocus extends StatelessWidget {
  const PlainFocus({super.key, required this.radius});

  final BorderRadius radius;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).focusColor,
      borderRadius: radius,
    ),
  );
}
