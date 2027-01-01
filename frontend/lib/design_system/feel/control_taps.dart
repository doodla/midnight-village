import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Every tap a player makes on a control of the kit ([Pressable]), whichever
/// screen or sheet it is on, for code that must know the player went on to
/// something else. It hears the finger lift, before the control acts on it,
/// and a screen reader's tap, which comes with no finger. A control needs
/// nothing for it.
class ControlTaps {
  ControlTaps._();

  static final instance = ControlTaps._();

  final _heard = <void Function(String? words)>[];

  /// Tells [heard] of every tap from now on, with the words a screen reader
  /// says for the control (null: it has none). Returns what stops it.
  VoidCallback listen(void Function(String? words) heard) {
    if (_heard.isEmpty) {
      SemanticsBinding.instance.addSemanticsActionListener(_spokenTap);
    }
    void mine(String? words) => heard(words);
    _heard.add(mine);
    return () {
      if (_heard.remove(mine) && _heard.isEmpty) {
        SemanticsBinding.instance.removeSemanticsActionListener(_spokenTap);
      }
    };
  }

  /// A finger lifted off [control], still on it.
  void lifted(BuildContext control) {
    if (_heard.isEmpty) return;
    String? words;
    control.visitAncestorElements((e) {
      if (e.widget case Semantics(:final properties)) words = properties.label;
      return words == null;
    });
    _tell(words);
  }

  /// An answer given with no control: the phone's Back, a tap beside a sheet.
  void other() => _tell(null);

  void _tell(String? words) {
    for (final heard in [..._heard]) {
      heard(words);
    }
  }

  void _spokenTap(SemanticsActionEvent event) {
    if (event.type != SemanticsAction.tap) return;
    final data = _node(event)?.getSemanticsData();
    // Read out as it changes: a story's way on, no control.
    if (data?.flagsCollection.isLiveRegion ?? false) return;
    _tell(data?.label);
  }

  static SemanticsNode? _node(SemanticsActionEvent event) {
    SemanticsNode? found;
    bool look(SemanticsNode node) {
      if (node.id == event.nodeId) found = node;
      if (found == null) node.visitChildren(look);
      return found == null;
    }

    for (final view in RendererBinding.instance.renderViews) {
      if (view.flutterView.viewId != event.viewId) continue;
      if (view.owner?.semanticsOwner?.rootSemanticsNode case final root?) {
        look(root);
      }
    }
    return found;
  }
}
