import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

// The amber rule (docs/specs/frontend/first-time-play.md, copy rule 10): one
// amber fill per screen, and it is the primary button; nothing else is amber
// (art aside). Counted on what is laid out: each box's fill, border and
// shadows, each run of text, and each acting primary button (dressed in
// paper, its amber is a paper piece, not a box's fill). Held by the screen
// sweep on every catalogue state ([amberProblems], sweep_run.dart) and by the
// fit sweep on every page of the component sheet (fit_sweep_test.dart).

/// Every skin's amber, on every ground.
final Set<Color> skinAmbers = {
  for (final id in SkinId.values)
    for (final kind in GroundKind.values) id.skin.ground(kind).accent,
};

/// Every place [amber] is painted in the front route (what is under an open
/// sheet is its own page's), by what paints it.
({List<Element> fills, List<String> elsewhere}) amberOnScreen(
  Set<Color> amber,
) {
  bool front(Element e) => ModalRoute.of(e)?.isCurrent ?? true;
  final fills = <Element>[];
  final elsewhere = <String>[];
  for (final element in find.byType(DecoratedBox).evaluate()) {
    final box = element.renderObject;
    if (box is! RenderDecoratedBox || !box.hasSize || box.size.isEmpty) {
      continue;
    }
    if (!front(element)) continue;
    final decoration = box.decoration;
    if (decoration is! BoxDecoration) continue;
    if (amber.contains(decoration.color)) fills.add(element);
    final border = decoration.border;
    if (border is Border &&
        [
          border.top,
          border.left,
          border.right,
          border.bottom,
        ].any((side) => amber.contains(side.color) && side.width > 0)) {
      elsewhere.add('a border (${element.widget.runtimeType})');
    }
    if (decoration.boxShadow?.any((s) => amber.contains(s.color)) ?? false) {
      elsewhere.add('a shadow (${element.widget.runtimeType})');
    }
  }
  for (final element in find.byType(RichText).evaluate()) {
    final paragraph = element.renderObject;
    if (paragraph is! RenderParagraph || !front(element)) continue;
    paragraph.text.visitChildren((span) {
      if (amber.contains(span.style?.color)) {
        elsewhere.add('text "${span.toPlainText()}"');
      }
      return true;
    });
  }
  return (fills: fills, elsewhere: elsewhere);
}

bool inPrimaryButton(Element element) {
  var inside = false;
  element.visitAncestorElements((ancestor) {
    inside = ancestor.widget is PrimaryButton;
    return !inside;
  });
  return inside;
}

/// The labels of the acting primary buttons in the front route: each is an
/// amber plaque, in either dress.
List<String> amberPlaques() => [
  for (final e in find.byType(PrimaryButton).evaluate())
    if (e.widget case final PrimaryButton b
        when b.phase == ButtonPhase.ready &&
            (ModalRoute.of(e)?.isCurrent ?? true))
      b.label,
];

/// What breaks the amber rule on the screen as drawn, one line each: at most
/// one amber plaque, no amber fill but a primary button's, no amber border,
/// shadow or text. [onePlaque] false: a page that is not one screen (a sheet
/// of parts) may show several buttons.
List<String> amberProblemsOf({bool onePlaque = true}) {
  final found = amberOnScreen(skinAmbers);
  final plaques = amberPlaques();
  final fills = found.fills.where((e) => !inPrimaryButton(e)).toList();
  return [
    if (onePlaque && plaques.length > 1)
      '${plaques.length} amber plaques (${plaques.join(', ')}): one per '
          'screen. Fix: the others are SecondaryButton or quiet',
    for (final e in fills)
      'an amber fill that is not the primary button (${e.widget.runtimeType})'
          '. Fix: amber is the main action\'s alone',
    for (final what in found.elsewhere)
      'amber in $what. Fix: amber is the main action\'s fill alone',
  ];
}

/// The screen sweep's rule (sweep_run.dart).
List<String> amberProblems(WidgetTester tester, Size screen) =>
    amberProblemsOf();
