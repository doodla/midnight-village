import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/press.dart';

// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
// How `settled_parts.dart` judges a finger on a part that is down already
// (`Pressable.held`): it has no press left to give, so it is read from its
// pixels, which must change under the finger and only then.

/// Down for its answer, whoever touches what (`Pressable.held`): no finger's
/// press.
bool isHeld(RenderPressLayer press) =>
    (press.debugCreator! as DebugCreator).element
        .findAncestorWidgetOfExactType<Pressable>()
        ?.held ??
    false;

bool isInside(RenderObject r, RenderObject? of) {
  for (RenderObject? p = r; p != null; p = p.parent) {
    if (identical(p, of)) return true;
  }
  return false;
}

/// What [press], down already, looks like now.
Future<List<int>> _picture(WidgetTester tester, RenderPressLayer press) async {
  final bytes = await tester.runAsync(() async {
    // ignore: invalid_use_of_protected_member
    final image = await (press.layer! as OffsetLayer).toImage(
      Offset.zero & press.size,
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  return bytes!;
}

/// The part under a finger that is down before the finger lands.
class DownAlready {
  DownAlready._(this._press, this._was, this._rests);

  final RenderPressLayer _press;
  final List<int> _was;

  /// Alike [frames] apart with no finger on it: what changes next is the
  /// finger's.
  final bool _rests;

  /// The one of [down] that [taker] is, looked at before the finger; null
  /// where none is.
  static Future<DownAlready?> at(
    WidgetTester tester,
    Element taker,
    Iterable<RenderPressLayer> down,
    Future<void> Function() frames,
  ) async {
    final box = taker.renderObject!;
    final press = down
        .where((p) => isHeld(p) && (isInside(p, box) || isInside(box, p)))
        .firstOrNull;
    if (press == null) return null;
    final was = await _picture(tester, press);
    await frames();
    return DownAlready._(
      press,
      was,
      listEquals(was, await _picture(tester, press)),
    );
  }

  /// Whether it looks different now, with the finger on it.
  Future<bool> answers(WidgetTester tester) async =>
      _rests && !listEquals(_was, await _picture(tester, _press));
}
