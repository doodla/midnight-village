import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/press.dart';

import 'finger.dart';

/// One control a finger can press on the screen now: the words a screen
/// reader says for it (empty: none), and which of those with the same words.
typedef LiveControl = ({String words, int nth});

/// Every control of the kit on the screen that takes a finger, in the tree's
/// order: whatever the screen shows, no list of names.
List<LiveControl> liveControls(WidgetTester tester) {
  final seen = <String, int>{};
  return [
    for (final (words, _) in _live(tester))
      (words: words, nth: seen.update(words, (n) => n + 1, ifAbsent: () => 0)),
  ];
}

/// Presses [control] as a finger does, scrolled into view.
Future<void> pressControl(WidgetTester tester, LiveControl control) async {
  Element find() => [
    for (final (words, element) in _live(tester))
      if (words == control.words) element,
  ][control.nth];
  await Scrollable.ensureVisible(find(), alignment: 0.5);
  await tester.pump();
  final box = find().renderObject! as RenderBox;
  final at = box.localToGlobal(box.size.center(Offset.zero));
  await pressAtLikeAFinger(tester, at);
}

Iterable<(String, Element)> _live(WidgetTester tester) sync* {
  for (final element in find.byType(Pressable).evaluate()) {
    if (!(element.widget as Pressable).enabled) continue;
    yield (_spoken(element), element);
  }
}

String _spoken(Element control) {
  String? words;
  control.visitAncestorElements((e) {
    if (e.widget case Semantics(:final properties)) words = properties.label;
    return words == null;
  });
  return (words ?? '').replaceAll('\n', ' ');
}
