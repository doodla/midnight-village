import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/hanging_lantern.dart';
import 'package:midnight_village/design_system/primitives/paper_lantern.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';

import 'name_pieces.dart';
import 'settled_parts.dart';
import 'truncated_text.dart';

// The screen's one lantern (`HangingLantern`), wherever a state shows it:
// - it never lies on a card, a name or a control: its body, its cord and,
//   lit, its glow keep off every piece of the kit, every word drawn and
//   every tap target, other than what it hangs inside;
// - its cord starts at a real edge: the top of the screen, or a band's,
//   a title's, the body's shown foot or the cobbles' edge (`LanternEdge`);
// - "Try again" and the lantern are one sign: never more than one gap
//   (`Space.md`) apart;
// - one lantern at a time.

/// A lantern shown: where its cord starts, its cord, its body and its glow.
class _Shown {
  _Shown(this.element, this.top, this.cord, this.body, this.glow);

  final Element element;
  final Offset top;
  final Rect cord;
  final Rect body;
  final Rect? glow;

  Rect get whole => cord.expandToInclude(body);
}

T? _below<T extends Widget>(Element e) {
  T? found;
  void visit(Element c) {
    if (found != null) return;
    if (c.widget is T) {
      found = c.widget as T;
      return;
    }
    c.visitChildren(visit);
  }

  e.visitChildren(visit);
  return found;
}

Element? _belowElement<T extends Widget>(Element e) {
  Element? found;
  void visit(Element c) {
    if (found != null) return;
    if (c.widget is T) {
      found = c;
      return;
    }
    c.visitChildren(visit);
  }

  e.visitChildren(visit);
  return found;
}

bool _current(Element e) => ModalRoute.of(e)?.isCurrent ?? true;

List<_Shown> _lanterns(Size screen) {
  final out = <_Shown>[];
  for (final e in find.byType(HangingLantern).evaluate()) {
    final slide = _below<SlideTransition>(e);
    final paper = _belowElement<PaperLantern>(e);
    final box = paper?.renderObject;
    if (slide == null || box is! RenderBox || !box.hasSize) continue;
    if (slide.position.value.dy < -0.01) continue;
    if (isUnseen(paper!, box) || !_current(e)) continue;
    final lantern = paper.widget as PaperLantern;
    final w = lantern.width;
    final m = box.getTransformTo(null);
    Offset at(double x, double y) =>
        MatrixUtils.transformPoint(m, Offset(x, y));
    final top = at(w / 2, 0);
    final knot = at(w / 2, lantern.cord);
    final cord = Rect.fromPoints(top, knot).inflate(0.5);
    final body = MatrixUtils.transformRect(
      m,
      Rect.fromLTWH(0, lantern.cord, w, box.size.height - lantern.cord),
    );
    if (!body.overlaps(Offset.zero & screen)) continue;
    final middle = at(
      w / 2,
      lantern.cord + PaperLantern.capHeight(w) + PaperLantern.bodyHeight(w) / 2,
    );
    final glow = lantern.lit > 0
        ? Rect.fromCircle(center: middle, radius: w * 1.25)
        : null;
    out.add(_Shown(e, top, cord, body, glow));
  }
  return out;
}

bool _holds(Element outer, Element inner) {
  var found = false;
  inner.visitAncestorElements((a) {
    found = identical(a, outer);
    return !found;
  });
  return found;
}

Rect _rectOf(RenderBox box) =>
    MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);

/// The part of [box] a viewport or a clip round it lets show.
Rect _shownOf(RenderBox box) {
  var rect = _rectOf(box);
  for (var p = box.parent; p != null; p = p.parent) {
    if (p is RenderBox &&
        p.hasSize &&
        (p is RenderAbstractViewport ||
            p is RenderClipRect ||
            p is RenderClipRRect ||
            p is RenderClipPath)) {
      rect = rect.intersect(_rectOf(p));
      if (rect.isEmpty || rect.width < 0 || rect.height < 0) return Rect.zero;
    }
  }
  return rect;
}

bool _seen(Element e) {
  final r = e.renderObject;
  return r is RenderBox &&
      r.hasSize &&
      r.attached &&
      !r.size.isEmpty &&
      !isUnseen(e, r) &&
      _current(e);
}

/// What the lantern must keep off: pieces of the kit, words, tap targets,
/// each with what it is.
List<(Element, Rect, String)> _keepOff(WidgetTester tester, _Shown lantern) {
  final out = <(Element, Rect, String)>[];
  bool own(Element e) =>
      _holds(e, lantern.element) || _holds(lantern.element, e);
  void walk(Element e) {
    if (isKitPiece(e.widget) && _seen(e) && !own(e)) {
      final r = e.renderObject! as RenderBox;
      out.add((e, _shownOf(r), 'a ${e.widget.runtimeType}'));
    }
    e.visitChildren(walk);
  }

  tester.binding.rootElement?.visitChildren(walk);
  for (final e in find.byType(RichText).evaluate()) {
    final p = e.renderObject;
    if (p is! RenderParagraph || !_seen(e) || own(e)) continue;
    final text = p.text.toPlainText().trim();
    if (text.isEmpty) continue;
    out.add((e, _shownOf(p), '"${text.replaceAll('\n', ' ')}"'));
  }
  for (final e in tapTakers(tester)) {
    if (own(e)) continue;
    out.add((
      e,
      _shownOf(e.renderObject! as RenderBox),
      'a control (${partOf(e)})',
    ));
  }
  return out;
}

double _apart(Rect a, Rect b) {
  final dx = math.max(0.0, math.max(a.left - b.right, b.left - a.right));
  final dy = math.max(0.0, math.max(a.top - b.bottom, b.top - a.bottom));
  return math.sqrt(dx * dx + dy * dy);
}

/// Whether [top] lies on a real edge: the screen's top, or a marked edge's
/// top or bottom that runs over it.
bool _onEdge(Offset top) {
  if (top.dy.abs() <= 1) return true;
  var on = false;
  void walk(Element e) {
    if (on) return;
    if (e.widget is LanternEdge) {
      final r = e.renderObject;
      if (r is RenderBox && r.hasSize && r.attached) {
        final rect = _rectOf(r);
        if (top.dx >= rect.left - 0.5 &&
            top.dx <= rect.right + 0.5 &&
            ((top.dy - rect.top).abs() <= 1 ||
                (top.dy - rect.bottom).abs() <= 1)) {
          on = true;
          return;
        }
      }
    }
    e.visitChildren(walk);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(walk);
  return on;
}

String _r(Rect r) =>
    '(${r.left.toStringAsFixed(0)}, ${r.top.toStringAsFixed(0)}, '
    '${r.width.toStringAsFixed(0)}x${r.height.toStringAsFixed(0)})';

/// What is wrong with the screen's lantern now, one line each.
List<String> lanternProblems(WidgetTester tester, Size screen) {
  final shown = _lanterns(screen);
  final problems = <String>[
    if (shown.length > 1)
      'more than one lantern shows (${shown.length}): a screen has one',
  ];
  for (final lantern in shown) {
    if (!_onEdge(lantern.top)) {
      problems.add(
        'the lantern\'s cord starts at '
        '(${lantern.top.dx.toStringAsFixed(0)}, '
        '${lantern.top.dy.toStringAsFixed(0)}), on no edge: it hangs from '
        'the top of the screen or a LanternEdge (hanging_lantern.dart)',
      );
    }
    for (final (_, rect, what) in _keepOff(tester, lantern)) {
      for (final (part, mine) in [
        ('body', lantern.body),
        ('cord', lantern.cord),
        if (lantern.glow case final glow?) ('glow', glow),
      ]) {
        if (liesOnRect(mine, rect)) {
          problems.add(
            'the lantern\'s $part ${_r(mine)} lies on $what ${_r(rect)}: '
            'it never sits on a card, a name or a control',
          );
        }
      }
    }
  }
  for (final e in find.byType(PaperScrap).evaluate()) {
    final scrap = e.widget as PaperScrap;
    if (scrap.label != BannerCopy.tryAgain || !_seen(e)) continue;
    final rect = _rectOf(e.renderObject! as RenderBox);
    if (!rect.overlaps(Offset.zero & screen)) continue;
    final near = shown
        .map((l) => _apart(l.whole, rect))
        .fold<double?>(null, (a, b) => a == null ? b : math.min(a, b));
    if (near == null) {
      problems.add('"Try again" ${_r(rect)} shows with no lantern beside it');
    } else if (near > Space.md + 1) {
      problems.add(
        '"Try again" ${_r(rect)} is ${near.toStringAsFixed(0)} from the '
        'lantern: the two are one sign, one gap (${Space.md}) apart at most',
      );
    }
  }
  return problems;
}
