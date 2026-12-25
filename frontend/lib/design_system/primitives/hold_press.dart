import 'package:flutter/widgets.dart';

import '../layout/space.dart';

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

/// Where [touch] is on the card at [context], as a share of its size where it
/// was last laid out (a hold is taken at the start of a frame, before its
/// layout).
Offset shareOfCard(BuildContext context, Offset touch) {
  final box = context.findRenderObject();
  final size = box is RenderBox && box.hasSize ? box.size : null;
  if (size == null || size.isEmpty) return const Offset(0.5, 0.5);
  return Offset(touch.dx / size.width, touch.dy / size.height);
}

/// How far down the overlay of [context] the widget at [above] reaches, with
/// its air: a face stays under it. Zero for none.
double footOf(GlobalKey? above, BuildContext context) {
  final box = above?.currentContext?.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return 0;
  final overlay = Overlay.of(context).context.findRenderObject();
  return box.localToGlobal(Offset(0, box.size.height), ancestor: overlay).dy +
      Space.sm;
}
