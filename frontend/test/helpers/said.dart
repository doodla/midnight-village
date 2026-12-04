import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the phone tells the player as [words], as a screen reader hears it:
/// the widgets whose own node in the semantics tree says them (alone, or as
/// one line of what it says). Shown words a screen reader never gets (no
/// size, left out) are not said; nor is a sign that only shows.
Finder said(String words) => _Said(words);

class _Said extends MatchFinder {
  _Said(this.words);

  final String words;
  Set<SemanticsNode> _heard = const {};

  @override
  String get description => 'said "$words"';

  @override
  Iterable<Element> findInCandidates(Iterable<Element> candidates) {
    _heard = _heardNodes();
    return super.findInCandidates(candidates);
  }

  @override
  bool matches(Element candidate) {
    if (candidate is! RenderObjectElement) return false;
    final node = candidate.renderObject.debugSemantics;
    if (node == null || !_heard.contains(node)) return false;
    final label = node.getSemanticsData().label;
    return label == words || label.split('\n').contains(words);
  }

  static Set<SemanticsNode> _heardNodes() {
    final heard = <SemanticsNode>{};
    final owners = <SemanticsOwner>[];
    void owner(PipelineOwner p) {
      if (p.semanticsOwner case final o?) owners.add(o);
      p.visitChildren(owner);
    }

    owner(RendererBinding.instance.rootPipelineOwner);
    if (owners.isEmpty) {
      throw StateError('said() reads the semantics tree: semantics are off');
    }
    bool visit(SemanticsNode node) {
      if (!node.isMergedIntoParent && !node.isInvisible) heard.add(node);
      node.visitChildren(visit);
      return true;
    }

    for (final o in owners) {
      if (o.rootSemanticsNode case final root?) visit(root);
    }
    return heard;
  }
}
