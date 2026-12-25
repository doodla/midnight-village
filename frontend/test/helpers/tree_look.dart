import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

// One look at the tree, for rules that ask a screen the same things over and
// over at one phone and text size (`checkDrawn`, screen_sweep.dart). They only
// read, so what one of them found stands for the next.

/// [widget]'s class by name, as `'${widget.runtimeType}'` says it. Making the
/// name is slow and the rules ask it of every widget round every word, but
/// there are few classes: each one's is made once.
String widgetName(Widget widget) {
  final type = widget.runtimeType;
  return _names[type] ??= '$type';
}

final _names = <Type, String>{};

/// Runs [rules], which change nothing on the screen (no frame, no finger):
/// in them, [everyDrawn] walks the tree once for all of them.
List<String> oneLook(List<String> Function() rules) {
  _look = _Look();
  try {
    return rules();
  } finally {
    _look = null;
  }
}

/// What `find.byType(type).evaluate()` finds, in its order.
List<Element> everyDrawn(Type type) {
  final look = _look;
  if (look == null) return find.byType(type).evaluate().toList();
  return look.byType[type] ?? const [];
}

/// What [ask] says of [element], asked once in a look.
bool oncePerLook(Element element, bool Function() ask) {
  final look = _look;
  if (look == null) return ask();
  return look.answers[element] ??= ask();
}

_Look? _look;

class _Look {
  final answers = Map<Element, bool>.identity();

  /// Every element a finder looks at (none offstage), by its widget's class.
  late final Map<Type, List<Element>> byType = () {
    final found = <Type, List<Element>>{};
    final root = WidgetsBinding.instance.rootElement!;
    for (final e in collectAllElementsFrom(root, skipOffstage: true)) {
      (found[e.widget.runtimeType] ??= []).add(e);
    }
    return found;
  }();
}
