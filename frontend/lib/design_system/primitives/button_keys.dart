import 'package:material_ui/material_ui.dart';

/// The keyboard's focus and its keys for a `PrimaryButton`, round everything
/// that is built anew when the button changes (the ink under it takes only the
/// finger): the focus stays while a tap is on its way ([held]) and when the
/// answer comes.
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
