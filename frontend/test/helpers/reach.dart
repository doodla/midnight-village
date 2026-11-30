// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screen_cases/reach_not_yet.dart';
import 'settled_parts.dart';

// The sweep's reach rule: everything a finger can tap or hold on the screen
// is at least 48 by 48 where the finger lands, and a screen reader can say it
// and press it. The cases come from the tree a finger hits ([tapTakers], the
// press check's own list), never from the screen reader's: a tap hidden from
// the screen reader still counts, and nothing is skipped for where it lies
// (at the screen's edge, first in a scroll view, scrolled out of view, last
// in a sheet). Each is sized by the area that takes the pointer, found by
// hit-testing the detector itself: padding round a part that takes no hit is
// not counted. A kit piece on [reachNotYet] keeps the size it is listed at
// until its pass, never less; one on [reachUnspoken] says where a screen
// reader has what it does instead.
// What it cannot catch: a part drawn smaller than its hit area (it looks
// small and touches big), and a hit area of an odd shape, measured across the
// point nearest its middle that takes the finger.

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

  /// A screen reader can tap or hold it: a node of its size does.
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
List<Reach> reaches(WidgetTester tester) => [
  for (final e in tapTakers(tester))
    if (ModalRoute.of(e)?.isCurrent ?? true) _reach(e),
];

Reach _reach(Element detector) {
  final box = detector.renderObject! as RenderBox;
  final (hit, at) = _hit(box);
  final data = at == null ? null : _spoken(box, at)?.getSemanticsData();
  return Reach(
    detector: detector,
    hit: hit,
    label: [
      data?.label ?? '',
      data?.tooltip ?? '',
    ].where((s) => s.trim().isNotEmpty).join(' ').replaceAll('\n', ' '),
    pressable: data != null,
    part: partOf(detector),
    listed: _nearest(detector, reachNotYet.keys),
    unspoken: _nearest(detector, reachUnspoken.keys),
  );
}

/// The nearest of [pieces] round [detector], itself first.
String? _nearest(Element detector, Iterable<String> pieces) {
  String? found;
  void ask(Element e) {
    final name = '${e.widget.runtimeType}';
    if (pieces.contains(name)) found = name;
  }

  ask(detector);
  if (found == null) {
    detector.visitAncestorElements((e) {
      ask(e);
      return found == null;
    });
  }
  return found;
}

/// The screen reader's node that does what [box] does: the smallest that
/// taps or holds at [at] (where a finger takes [box], on the screen), and no
/// more than twice [box]'s size (a card's node is not its corner's minus).
SemanticsNode? _spoken(RenderBox box, Offset at) {
  final own = _area(
    MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size),
  );
  SemanticsNode? best;
  var bestArea = double.infinity;
  void visit(SemanticsNode node, Matrix4 toScreen) {
    final m = toScreen.clone();
    if (node.transform case final t?) m.multiply(t);
    final rect = MatrixUtils.transformRect(m, node.rect);
    final data = node.getSemanticsData();
    final acts =
        data.hasAction(SemanticsAction.tap) ||
        data.hasAction(SemanticsAction.longPress);
    if (acts && rect.inflate(0.5).contains(at) && _area(rect) < bestArea) {
      best = node;
      bestArea = _area(rect);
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
  return bestArea <= 2 * own + 1 ? best : null;
}

double _area(Rect r) => r.width * r.height;

/// How far apart, in half pixels, the hit area is walked.
const _step = 0.5;

/// The area of [box] that takes a finger, on the screen: across and down
/// through the point nearest its middle that takes one (turned and scaled as
/// drawn). Zero when no point of it does.
Size hitArea(RenderBox box) => _hit(box).$1;

/// [hitArea], and the point on the screen it was measured through.
(Size, Offset?) _hit(RenderBox box) {
  final size = box.size;
  bool hits(Offset p) => box.hitTest(BoxHitTestResult(), position: p);
  final toScreen = box.getTransformTo(null);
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
  Offset? through;
  var tried = 0;
  for (final seed in seeds) {
    if (!hits(seed)) continue;
    double end(double dir, bool sideways, double limit, double scale) {
      var v = sideways ? seed.dx : seed.dy;
      final from = v;
      while ((v - from).abs() * scale < fingerSide) {
        final next = v + dir * _step;
        if (next <= 0 || next >= limit) return dir < 0 ? 0 : limit;
        final p = sideways ? Offset(next, seed.dy) : Offset(seed.dx, next);
        if (!hits(p)) return v + dir * _step / 2;
        v = next;
      }
      return v;
    }

    final left = end(-1, true, size.width, across);
    final right = end(1, true, size.width, across);
    final top = end(-1, false, size.height, down);
    final bottom = end(1, false, size.height, down);
    final found = Size(
      apart(Offset(left, seed.dy), Offset(right, seed.dy)),
      apart(Offset(seed.dx, top), Offset(seed.dx, bottom)),
    );
    if (math.min(found.width, found.height) >
        math.min(best.width, best.height)) {
      best = found;
      through = MatrixUtils.transformPoint(toScreen, seed);
    }
    if (++tried == 3 || _roomy(best)) break;
  }
  return (best, through);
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
