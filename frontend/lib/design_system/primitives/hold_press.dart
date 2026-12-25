import 'package:flutter/widgets.dart';

/// Whether the `HoldToReveal` round this cover is being held now: the
/// hold cue's ring fills while it is ([HoldCue]).
class HoldPress extends InheritedWidget {
  const HoldPress({super.key, required this.held, required super.child});

  final bool held;

  /// False outside a `HoldToReveal`.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HoldPress>()?.held ?? false;

  @override
  bool updateShouldNotify(HoldPress old) => old.held != held;
}

/// Slides a held face that is taller than its room, with the finger that holds
/// it: up for more, down again for its top. A finger with no way left to go
/// slides it from wherever it turns back.
class HoldSlide extends ScrollController {
  var _down = 0.0;

  /// The finger that has just opened the face is where it came down.
  void start() => _down = 0;

  /// The finger is now this far [down] from there.
  void follow(double down) {
    final by = down - _down;
    _down = down;
    if (hasClients) {
      jumpTo((offset - by).clamp(0, position.maxScrollExtent));
    }
  }
}
