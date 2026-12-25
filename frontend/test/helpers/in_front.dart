import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/foot_row.dart';

import 'settled_parts.dart';

/// [e] is on what lies on top: in the front route, and not on the screen under
/// this phone's open settings. They are a layer over every route, not a route,
/// and put the screens under them out of reach: [FootTaken] says so, and
/// [underSettingsProblems] holds that it is so.
bool inFront(Element e) =>
    (ModalRoute.of(e)?.isCurrent ?? true) && !_underSettings(e);

bool _underSettings(Element e) =>
    e.getInheritedWidgetOfExactType<FootTaken>()?.taken ?? false;

/// The rules leave out what lies under the open settings ([inFront]), so it
/// is really out of reach: a finger at the middle of anything there that takes
/// one does not get to it, and nothing there that can be done is in what a
/// screen reader is given. Empty while no settings are open.
List<String> underSettingsProblems(WidgetTester tester, Size screen) {
  final under = <Element>[];
  void visit(Element e) {
    if (_underSettings(e)) under.add(e);
    e.visitChildren(visit);
  }

  tester.binding.rootElement?.visitChildren(visit);
  if (under.isEmpty) return const [];
  final told = _told();
  return [
    if (told.isEmpty) 'the screen reader is given nothing: it proves nothing',
    for (final e in under)
      if ((takesTapOrHold(e.widget) || e.widget is EditableText) &&
          _reached(tester, e))
        'under the open settings a finger still reaches ${partOf(e)}. '
            '$_fix',
    for (final MapEntry(key: node, value: words) in {
      for (final e in under)
        if (e is RenderObjectElement)
          if (e.renderObject.debugSemantics case final node?
              when told.contains(node))
            node: node.getSemanticsData().label,
    }.entries)
      if (node.getSemanticsData().actions != 0)
        'under the open settings a screen reader is still given "$words". '
            '$_fix',
  ];
}

const _fix =
    'Fix: SettingsLayer (settings_layer.dart) closes off the screen under it '
    'while it says FootTaken';

/// A finger at the middle of [e] gets to it, whatever else it gets to.
bool _reached(WidgetTester tester, Element e) {
  final box = e.renderObject;
  if (box is! RenderBox || !box.attached || !box.hasSize) return false;
  final middle = box.localToGlobal(box.size.center(Offset.zero));
  return tester
      .hitTestOnBinding(middle)
      .path
      .any((entry) => identical(entry.target, box));
}

/// Every node a screen reader is given now.
Set<SemanticsNode> _told() {
  final out = <SemanticsNode>{};
  bool visit(SemanticsNode node) {
    out.add(node);
    node.visitChildren(visit);
    return true;
  }

  for (final view in RendererBinding.instance.renderViews) {
    final root = view.owner?.semanticsOwner?.rootSemanticsNode;
    if (root != null) visit(root);
  }
  return out;
}
