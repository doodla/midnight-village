import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/hanging_lantern.dart';
import 'package:midnight_village/design_system/primitives/paper_lantern.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/screen_lantern.dart';

import 'name_pieces.dart';
import 'settled_parts.dart';
import 'truncated_text.dart';

// The screen's one lantern (`HangingLantern`), wherever a state shows it:
// - it never lies on a card, a name or a control: its body, its cord and,
//   lit, its glow keep off every piece of the kit, every word drawn and
//   every tap target, other than what it hangs inside;
// - its cord starts at a real edge: the top of the screen, or a band's,
//   a title's, the body's shown foot or the cobbles' edge (`LanternEdge`);
// - the screen's own (`ScreenLantern`, the server out of reach) hangs over
//   the screen, so it never moves what is there, from the top in the middle
//   on a cord as long as the phone's top inset; it may lie on paper, never
//   on a word or a control;
// - it is never larger than a wait's (`Sizes.hangLantern`), and a hanging
//   screen's lantern never smaller than `Sizes.hangLanternLeast`;
// - "Try again" and the lantern are one sign: never more than one gap
//   (`Space.md`) apart;
// - one lantern at a time;
// - lit or not, under every screen's lantern's home, in its column (the
//   least lantern and `Space.xs` each side), no letter's ink starts above
//   its foot and a hair, under the inset, but in a list scrolled or with
//   the keyboard up: the header keeps that room, so the lantern covers no
//   word.

class _Shown {
  _Shown(
    this.element,
    this.top,
    this.cord,
    this.body,
    this.glow,
    this.size,
    this.screens,
  );

  final Element element;
  final Offset top;
  final Rect cord;
  final Rect body;
  final Rect? glow;
  final double size;

  /// The screen it is the own lantern of (`ScreenLantern`), or null.
  final Element? screens;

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
    out.add(_Shown(e, top, cord, body, glow, w, _screenOf(e)));
  }
  return out;
}

/// The [ScreenLantern] [lantern] is the own lantern of: hung over the
/// screen, not inside it.
Element? _screenOf(Element lantern) {
  Element? screen;
  lantern.visitAncestorElements((a) {
    if (a.widget is ScreenLantern) screen = a;
    return screen == null;
  });
  final own = screen;
  if (own == null) return null;
  final inside = (own.widget as ScreenLantern).child;
  var under = false;
  lantern.visitAncestorElements((a) {
    under = identical(a.widget, inside);
    return !under && !identical(a, own);
  });
  return under ? null : own;
}

/// Where [screen]'s own lantern hangs from: the top of the screen in the
/// middle; and its cord, the phone's top inset.
(Offset, double) _home(Element screen) {
  final rect = _rectOf(screen.renderObject! as RenderBox);
  return (rect.topCenter, MediaQuery.paddingOf(screen).top);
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

/// The least lantern, cordless, and a hair: no word starts above it.
final _band =
    PaperLantern.heightFor(Sizes.hangLanternLeast, 0) + Space.hairline;

const _column = Sizes.hangLanternLeast + Space.xs * 2;

/// Whether [e] lies in a list the player has scrolled: words it carries
/// pass under the lantern and on.
bool _scrolled(Element e) {
  var scrolled = false;
  e.visitAncestorElements((a) {
    if (a is StatefulElement && a.state is ScrollableState) {
      final position = (a.state as ScrollableState).position;
      scrolled = position.pixels > position.minScrollExtent + 0.5;
    }
    return !scrolled;
  });
  return scrolled;
}

/// Whether the keyboard is up over [screen]: a scaffold takes it off what it
/// tells its body, so every [MediaQuery] above is asked.
bool _keyboardUp(Element screen) {
  var up = false;
  screen.visitAncestorElements((a) {
    final w = a.widget;
    up = w is MediaQuery && w.data.viewInsets.bottom > 0;
    return !up;
  });
  return up;
}

/// The highest point, between [left] and [right], of a line's top edge drawn
/// from [a] to [b]: a turned line rises at one end, and only what lies in
/// the column counts.
double _topIn(Offset a, Offset b, double left, double right) {
  final (l, r) = a.dx <= b.dx ? (a, b) : (b, a);
  if (r.dx - l.dx < 0.01) return math.min(a.dy, b.dy);
  double at(double x) => l.dy + (r.dy - l.dy) * (x - l.dx) / (r.dx - l.dx);
  final from = math.max(left, l.dx);
  final to = math.min(right, r.dx);
  if (from > to) return math.min(a.dy, b.dy);
  return math.min(at(from), at(to));
}

/// Every letter drawn in a screen's lantern's column above its band, at
/// rest: the words of a list scrolled, or of a page the keyboard pushed up,
/// pass under it.
List<String> _inBand() {
  final out = <String>[];
  for (final screen in find.byType(ScreenLantern).evaluate()) {
    if (!_current(screen)) continue;
    if (_keyboardUp(screen)) continue;
    final (home, inset) = _home(screen);
    final band = home.dy + inset + _band;
    final left = home.dx - _column / 2;
    final right = home.dx + _column / 2;
    for (final e
        in find
            .descendant(
              of: find.byWidget(screen.widget),
              matching: find.byType(RichText),
            )
            .evaluate()) {
      final p = e.renderObject;
      if (p is! RenderParagraph || !_seen(e) || _scrolled(e)) continue;
      final text = p.text.toPlainText();
      if (text.trim().isEmpty) continue;
      final shown = _shownOf(p);
      final m = p.getTransformTo(null);
      for (final box in p.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length),
      )) {
        final rect = box.toRect();
        final ink = MatrixUtils.transformRect(m, rect).intersect(shown);
        if (ink.width <= 0 || ink.height <= 0) continue;
        if (ink.right <= left || ink.left >= right) continue;
        final top = math.max(
          shown.top,
          _topIn(
            MatrixUtils.transformPoint(m, rect.topLeft),
            MatrixUtils.transformPoint(m, rect.topRight),
            left,
            right,
          ),
        );
        if (top < band - 0.01) {
          out.add(
            '"${text.trim().replaceAll('\n', ' ')}" starts at '
            '${top.toStringAsFixed(1)} in the screen\'s lantern\'s column, '
            'above its band (${band.toStringAsFixed(1)}): the header keeps '
            'the lantern\'s room (ClockBanner.titleTop, ScreenLantern.band)',
          );
          break;
        }
      }
    }
  }
  return out;
}

/// What is wrong with the screen's lantern now, one line each.
List<String> lanternProblems(WidgetTester tester, Size screen) {
  final shown = _lanterns(screen);
  final problems = <String>[
    ..._inBand(),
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
    if (lantern.screens case final screen?) {
      final (home, inset) = _home(screen);
      final cord = lantern.cord.height - 1;
      if ((lantern.top - home).distance > 1 || (cord - inset).abs() > 1) {
        problems.add(
          'the screen\'s own lantern hangs at '
          '(${lantern.top.dx.toStringAsFixed(0)}, '
          '${lantern.top.dy.toStringAsFixed(0)}) on a '
          '${cord.toStringAsFixed(0)} px cord: its home is the top of the '
          'screen in the middle (${home.dx.toStringAsFixed(0)}, '
          '${home.dy.toStringAsFixed(0)}), on the phone\'s top inset '
          '(${inset.toStringAsFixed(0)}) (screen_lantern.dart)',
        );
      }
      if (lantern.size < Sizes.hangLanternLeast - 0.01) {
        problems.add(
          'the screen\'s own lantern is ${lantern.size.toStringAsFixed(1)} '
          'px wide: a hanging screen lantern is at least '
          'Sizes.hangLanternLeast (${Sizes.hangLanternLeast}) wide',
        );
      }
    }
    if (lantern.size > Sizes.hangLantern + 0.01) {
      problems.add(
        'the lantern is ${lantern.size.toStringAsFixed(1)} wide: never '
        'larger than a wait\'s (Sizes.hangLantern, ${Sizes.hangLantern})',
      );
    }
    for (final (e, rect, what) in _keepOff(tester, lantern)) {
      if (lantern.screens != null && isKitPiece(e.widget)) continue;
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
