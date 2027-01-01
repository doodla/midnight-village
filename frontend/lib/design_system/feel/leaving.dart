import 'package:flutter/widgets.dart';

/// Tells a screen that it is going (`SceneSwitcher`): it is for the eyes
/// only. What a finger holds open in it closes, and opens nothing over the
/// next (`held_as_*_test.dart`), so no `showSkinSheet` there. The night's own
/// card at dawn goes with the finger instead (`OwnCardAtDawn`).
class LeavingScope extends InheritedWidget {
  const LeavingScope({super.key, required this.leaving, required super.child});

  final bool leaving;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LeavingScope>()?.leaving ??
      false;

  /// [of], asked once (in a gesture): told nothing later.
  static bool now(BuildContext context) =>
      context.getInheritedWidgetOfExactType<LeavingScope>()?.leaving ?? false;

  @override
  bool updateShouldNotify(LeavingScope old) => leaving != old.leaving;
}
