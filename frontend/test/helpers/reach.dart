// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/until_touched.dart';

import '../screen_cases/reach_not_yet.dart';
import 'settled_parts.dart';
import 'tree_look.dart';

// The sweep's reach rule: everything a finger can tap or hold on the screen
// is at least 48 by 48 where the finger lands, and a screen reader can say it
// and press it. The cases come from the tree a finger hits ([tapTakers], the
// press check's own list), never from the screen reader's: a tap hidden from
// the screen reader still counts, and nothing is skipped for where it lies
// (at the screen's edge, first in a scroll view, scrolled out of view, last
// in a sheet). Each is sized by the area that takes the pointer: each point
// is hit-tested from the screen's root (or, in a scroll view, from what it
// scrolls) and counts only when the hit reaches the detector, so padding that
// takes no hit, a clip round it and a part over it that takes the pointer are
// not counted. Its screen reader's node is found by where it lies: the node
// that taps or holds and lies most on it, unless another detector lies more
// on that node. A piece on [reachNotYet] keeps the size it is listed at until
// its pass, never less; one on [reachUnspoken] says where a screen reader has
// what it does instead.
// What it cannot catch: a part drawn smaller than its hit area (it looks
// small and touches big), a hit area of an odd shape, measured across the
// point nearest its middle that takes the finger, a gap under 4 px across it
// (walked 4 px apart, its edges then found to a quarter pixel), and a node
// that lies on a detector but does something else. A raw [Listener] is no
// case: lib/ has only those reach_listeners_test.dart lets through.

/// What a finger needs, both ways.
const fingerSide = 48.0;

/// One thing a finger can tap or hold, as a finger and a screen reader find
/// it.
class Reach {
  const Reach({
    required this.detector,
    required this.hit,
    required this.label,
    required this.pressable,
    required this.part,
    required this.listed,
    required this.unspoken,
  });

  final Element detector;

  /// The area that takes the finger, on the screen.
  final Size hit;

  /// What a screen reader says for it, on the node that presses it (empty:
  /// nothing).
  final String label;

  /// A screen reader can tap or hold it: a node of its own does.
  final bool pressable;

  /// The widgets round it, to name it.
  final String part;

  /// The kit piece on [reachNotYet] it belongs to, if any.
  final String? listed;

  /// The kit piece on [reachUnspoken] it belongs to, if any.
  final String? unspoken;

  /// Its name in a problem.
  String get name => label.isEmpty ? part : '"$label" ($part)';
}

/// Everything a finger can tap or hold in the front route (a part under an
/// open sheet is the sheet's page's business), on or off the screen.
List<Reach> reaches(WidgetTester tester) {
  final takers = [
    for (final e in tapTakers(tester))
      if (ModalRoute.of(e)?.isCurrent ?? true) e,
  ];
  final spoken = _spoken({for (final e in takers) e: _drawn(e)});
  final away = [
    for (final e in find.byType(UntilTouched).evaluate())
      if (e.renderObject case final RenderBox box) box,
  ];
  return [
    for (final e in takers)
      _reach(e, spoken[e] ?? (_seen(tester, e) ? null : _round(e)), away),
  ];
}

/// A finger at the middle of [e] reaches it: it is on the screen, not cut
/// off by a scroll view or a clip.
bool _seen(WidgetTester tester, Element e) {
  final box = e.renderObject! as RenderBox;
  final middle = _drawn(e).center;
  return tester
      .hitTestOnBinding(middle)
      .path
      .any((entry) => identical(entry.target, box));
}

/// For a detector out of sight (its node is cut to nothing): the screen
/// reader's node round it that taps or holds.
SemanticsNode? _round(Element e) {
  for (RenderObject? o = e.renderObject; o != null; o = o.parent) {
    var node = o.debugSemantics;
    if (node == null) continue;
    while (node!.isMergedIntoParent && node.parent != null) {
      node = node.parent;
    }
    final data = node.getSemanticsData();
    final acts =
        data.hasAction(SemanticsAction.tap) ||
        data.hasAction(SemanticsAction.longPress);
    return acts ? node : null;
  }
  return null;
}

Rect _drawn(Element e) {
  final box = e.renderObject! as RenderBox;
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

Reach _reach(Element detector, SemanticsNode? node, List<RenderBox> away) {
  final data = node?.getSemanticsData();
  return Reach(
    detector: detector,
    hit: hitArea(detector.renderObject! as RenderBox, away: away),
    label: [
      data?.label ?? '',
      data?.tooltip ?? '',
    ].where((s) => s.trim().isNotEmpty).join(' ').replaceAll('\n', ' '),
    pressable: data != null,
    part: partOf(detector),
    listed: _nearest(detector, reachNotYet.keys),
    unspoken: _nearest(detector, reachUnspoken.keys, own: true),
  );
}

/// The nearest of [pieces] round [detector], itself first. [own]: only when
/// [detector] is the piece's own, no other detector between them (a part
/// inside the piece is held to the rule).
String? _nearest(
  Element detector,
  Iterable<String> pieces, {
  bool own = false,
}) {
  String? found;
  var mine = true;
  void ask(Element e) {
    final name = widgetName(e.widget);
    if (pieces.contains(name)) found = name;
  }

  ask(detector);
  if (found == null) {
    detector.visitAncestorElements((e) {
      if (own && takesTapOrHold(e.widget)) {
        mine = false;
        return false;
      }
      ask(e);
      return found == null;
    });
  }
  return mine ? found : null;
}

/// The screen reader's node that does what each detector does, by where they
/// lie on the screen ([takers]: each detector's box): every node that taps or
/// holds belongs to the detectors that lie most on it (several, when they
/// share one box), and a detector takes the node it lies most on. So a card's
/// node is the card's, never its corner's minus (a node is cut to what its
/// scroll view shows).
Map<Element, SemanticsNode> _spoken(Map<Element, Rect> takers) {
  final out = <Element, (SemanticsNode, double)>{};
  void visit(SemanticsNode node, Matrix4 toScreen) {
    final m = toScreen.clone();
    if (node.transform case final t?) m.multiply(t);
    final rect = MatrixUtils.transformRect(m, node.rect);
    final data = node.getSemanticsData();
    if (data.hasAction(SemanticsAction.tap) ||
        data.hasAction(SemanticsAction.longPress)) {
      final on = {
        for (final MapEntry(key: e, value: r) in takers.entries)
          e: _area(rect.intersect(r)),
      };
      final most = on.values.fold(0.0, math.max);
      for (final MapEntry(key: e, value: area) in on.entries) {
        if (most == 0 || area < most * 0.9) continue;
        if (area > (out[e]?.$2 ?? 0)) out[e] = (node, area);
      }
    }
    if (node.mergeAllDescendantsIntoThisNode) return;
    node.visitChildren((child) {
      visit(child, m);
      return true;
    });
  }

  for (final view in RendererBinding.instance.renderViews) {
    final root = view.owner?.semanticsOwner?.rootSemanticsNode;
    if (root != null) visit(root, Matrix4.identity());
  }
  return {for (final MapEntry(:key, :value) in out.entries) key: value.$1};
}

double _area(Rect r) => r.width <= 0 || r.height <= 0 ? 0 : r.width * r.height;

/// How far apart the hit area is first walked, and how near its edge is
/// then found, in screen pixels.
const _stride = 4.0;
const _edge = 0.25;

/// The box a finger's hit on [box] is asked from: the screen's root, or the
/// content of the nearest scroll view round it (a scroll brings a part into
/// reach, so what lies over the scroll view is not counted).
RenderBox _askedFrom(RenderBox box) {
  var top = box;
  for (var p = box.parent; p is RenderBox; p = p.parent) {
    if (p is RenderAbstractViewport) break;
    top = p;
  }
  return top;
}

/// The area of [box] that takes a finger, on the screen: across and down
/// through the point nearest its middle that takes one (turned and scaled as
/// drawn). A point counts when a finger there, hit-tested from the screen's
/// root ([_askedFrom]), reaches [box]: a clip round it or a part over it that
/// takes the pointer is not counted; a layer on [away] (an [UntilTouched]: the
/// first touch puts it away) is looked under. Zero when no point of it does.
Size hitArea(RenderBox box, {List<RenderBox> away = const []}) {
  final size = box.size;
  final top = _askedFrom(box);
  final toTop = box.getTransformTo(top);
  final toScreen = box.getTransformTo(null);
  bool reaches(HitTestResult result) =>
      result.path.any((entry) => identical(entry.target, box));
  bool hits(Offset p) {
    final result = BoxHitTestResult();
    top.hitTest(result, position: MatrixUtils.transformPoint(toTop, p));
    if (reaches(result)) return true;
    for (final layer in away) {
      if (!result.path.any((entry) => identical(entry.target, layer))) {
        continue;
      }
      final under = _under(layer, MatrixUtils.transformPoint(toScreen, p));
      return under != null && reaches(under);
    }
    return false;
  }

  double apart(Offset a, Offset b) =>
      (MatrixUtils.transformPoint(toScreen, a) -
              MatrixUtils.transformPoint(toScreen, b))
          .distance;
  final across = apart(Offset.zero, const Offset(1, 0));
  final down = apart(Offset.zero, const Offset(0, 1));
  final middle = size.center(Offset.zero);
  final seeds = [
    middle,
    for (var i = 1; i < 10; i++)
      for (var j = 1; j < 10; j++)
        Offset(size.width * i / 10, size.height * j / 10),
  ]..sort((a, b) => (a - middle).distance.compareTo((b - middle).distance));
  var best = Size.zero;
  var tried = 0;
  for (final seed in seeds) {
    if (!hits(seed)) continue;
    double end(double dir, bool sideways, double limit, double scale) {
      Offset at(double v) => sideways ? Offset(v, seed.dy) : Offset(seed.dx, v);
      final from = sideways ? seed.dx : seed.dy;
      final far = from + dir * fingerSide / scale;
      final last = dir < 0 ? math.max(0.0, far) : math.min(limit, far);
      final stride = _stride / scale;
      var inside = from;
      double? outside;
      while (outside == null) {
        final next = inside + dir * stride;
        if ((next - last) * dir >= 0) {
          final edge = last - dir * math.min(_edge / scale, stride) / 4;
          if (hits(at(edge))) return last;
          outside = edge;
        } else if (hits(at(next))) {
          inside = next;
        } else {
          outside = next;
        }
      }
      var out = outside;
      while ((out - inside).abs() * scale > _edge) {
        final mid = (inside + out) / 2;
        if (hits(at(mid))) {
          inside = mid;
        } else {
          out = mid;
        }
      }
      return (inside + out) / 2;
    }

    final left = end(-1, true, size.width, across);
    final right = end(1, true, size.width, across);
    final topEdge = end(-1, false, size.height, down);
    final bottom = end(1, false, size.height, down);
    final found = Size(
      apart(Offset(left, seed.dy), Offset(right, seed.dy)),
      apart(Offset(seed.dx, topEdge), Offset(seed.dx, bottom)),
    );
    if (math.min(found.width, found.height) >
        math.min(best.width, best.height)) {
      best = found;
    }
    if (++tried == 3 || _roomy(best)) break;
  }
  return best;
}

/// What a finger at [global] reaches with [layer] put away: the stack it
/// lies in, asked without it.
HitTestResult? _under(RenderBox layer, Offset global) {
  RenderObject child = layer;
  var stack = layer.parent;
  while (stack != null && stack is! RenderStack) {
    child = stack;
    stack = stack.parent;
  }
  if (stack is! RenderStack) return null;
  final local = stack.globalToLocal(global);
  for (var c = stack.lastChild; c != null; c = stack.childBefore(c)) {
    if (identical(c, child)) continue;
    final at = c;
    final result = BoxHitTestResult();
    final offset = (c.parentData! as StackParentData).offset;
    if (result.addWithPaintOffset(
      offset: offset,
      position: local,
      hitTest: (r, p) => at.hitTest(r, position: p),
    )) {
      return result;
    }
  }
  return null;
}

bool _roomy(Size s) =>
    s.width >= fingerSide - 0.5 && s.height >= fingerSide - 0.5;

/// [s] as the reach rule weighs it: each side up to [fingerSide], past which
/// more says nothing.
Size fingerSized(Size s) => Size(
  math.min(s.width, fingerSide).roundToDouble(),
  math.min(s.height, fingerSide).roundToDouble(),
);

String _side(Size s) =>
    '${s.width.toStringAsFixed(0)}x${s.height.toStringAsFixed(0)}';

/// What a finger or a screen reader cannot reach, one line each: everything
/// a finger can tap or hold is 48 to touch both ways where the finger lands
/// ([hitArea]; a kit piece on [reachNotYet] keeps the size it is listed at,
/// never less), and a screen reader can say it and press it. Not asked: iOS's
/// 44 (under this 48), and contrast: contrast_test.dart holds the reading
/// floor's 7:1 on the ink as painted.
List<String> reachProblems(WidgetTester tester) {
  final problems = <String>[];
  for (final r in reaches(tester)) {
    final spoken = r.unspoken == null;
    if (spoken && !r.pressable) {
      problems.add(
        '${r.name} takes a tap or a hold a screen reader cannot press',
      );
    } else if (spoken && r.label.trim().isEmpty) {
      problems.add(
        '${r.name} takes a tap or a hold a screen reader cannot say',
      );
    }
    if (_roomy(r.hit)) continue;
    final listed = r.listed == null ? null : reachNotYet[r.listed];
    if (listed == null) {
      problems.add(
        '${r.name} takes a finger at ${_side(r.hit)}, under 48 to touch',
      );
      continue;
    }
    final now = fingerSized(r.hit);
    if (now.width < listed.size.width || now.height < listed.size.height) {
      problems.add(
        '${r.name} takes a finger at ${_side(r.hit)}, smaller than the '
        '${_side(listed.size)} it is listed at (reach_not_yet.dart, '
        '${r.listed})',
      );
    }
  }
  return problems;
}
