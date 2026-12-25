import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Flutter's own animations (every `AnimationController`, so every `Animated…`
/// widget) ask the binding whether the phone wants less movement, never the
/// page's `MediaQuery`. Here the player's own choice answers them first.
mixin ChosenMovement on SemanticsBinding {
  /// What the player chose; null until they have, and the phone's own setting
  /// is what counts. Set by `PhoneSettingsStore` alone.
  static bool? less;

  @override
  bool get disableAnimations => less ?? super.disableAnimations;
}

/// The app's binding: Flutter's, with [ChosenMovement].
class AppBinding extends WidgetsFlutterBinding with ChosenMovement {
  /// Once, first in `main`. A binding already there (a device test's) stays.
  static void ensureInitialized() {
    if (BindingBase.debugBindingType() == null) AppBinding();
  }
}
