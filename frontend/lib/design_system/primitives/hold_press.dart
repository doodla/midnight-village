import 'package:flutter/gestures.dart';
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
  var _slid = false;

  /// The face on screen has more than its room shows.
  bool get slides => hasClients && position.maxScrollExtent > 0;

  /// The finger went far enough to be sliding the face, not touching it: its
  /// lift is the end of that and no more. Never where nothing [slides].
  bool get slid => _slid;

  /// The finger that has just opened the face is where it came down.
  void start() {
    _down = 0;
    _slid = false;
  }

  /// The finger is now this far [down] from there.
  void follow(double down) {
    final by = down - _down;
    _down = down;
    if (slides && down.abs() > kTouchSlop) _slid = true;
    if (hasClients) {
      jumpTo((offset - by).clamp(0, position.maxScrollExtent));
    }
  }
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
