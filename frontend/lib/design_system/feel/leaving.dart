import 'package:flutter/widgets.dart';

/// Tells a screen that it is going (`SceneSwitcher`): it is for the eyes
/// only, and what a finger holds open in it closes.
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
