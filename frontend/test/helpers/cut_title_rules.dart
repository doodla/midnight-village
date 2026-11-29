// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/cut_title.dart';
import 'package:midnight_village/design_system/skin/skin.dart';

import 'name_pieces.dart';
import 'screen_sweep.dart';
import 'truncated_text.dart';

// The game's name cut from paper (`CutTitle`, 01 and the opening wait), a rule
// the screen sweep holds every catalogue state to (sweep_run.dart), at every
// phone and text size: wherever the title is drawn it is whole (inside the
// screen), nothing of the kit and no words lie on it, and it is never drawn
// larger than the skin's size (it does not grow with the phone's text; it
// gives way, smaller). That it does not move after it opens is the settled
// rule's (settled_test.dart).

const _here = 'frontend/test/helpers/cut_title_rules.dart';
const _primitive = 'frontend/lib/design_system/primitives/cut_title.dart';

/// What is wrong with every cut title on the tree as drawn.
List<String> cutTitleProblems(WidgetTester tester, Size screen) {
  final problems = <String>[];
  for (final e
      in find
          .byElementPredicate((e) => e is LeafRenderObjectElement)
          .evaluate()) {
    final drawn = CutTitle.letterSizeOf(e.renderObject);
    final render = e.renderObject;
    if (drawn == null || render is! RenderBox || !render.hasSize) continue;
    final skin = e.skin;
    final full = skin.typography.heroTitle.fontSize! * skin.parts.title.scale;
    if (drawn > full + 0.01) {
      problems.add(
        '$_here: the cut title grew with the text size: its letters are '
        '${drawn.toStringAsFixed(1)}, the skin says at most '
        '${full.toStringAsFixed(1)}. Fix: size it from the skin alone, never '
        'the text scaler ($_primitive, _RenderCutLetters.fullSize).',
      );
    }
    final box = ownRect(e);
    if (!onScreen(box, screen)) {
      problems.add(
        '$_here: the cut title is cut by the screen\'s edge at $box. Fix: let '
        'it give way, smaller ($_primitive, _RenderGiveWay and '
        'TitleParts.least), never push it off.',
      );
    }
    for (final other in _onTop(e)) {
      problems.add(
        '$_here: ${other.widget.runtimeType} lies on the cut title. Fix: '
        'give the title the room the page has left ($_primitive, BodyRoom).',
      );
    }
  }
  return problems;
}

/// The kit's pieces and the words drawn on the screen that lie on [title].
List<Element> _onTop(Element title) {
  final box = ownRect(title);
  final found = <Element>[];
  void visit(Element e) {
    if (identical(e, title)) return;
    final w = e.widget;
    if (isKitPiece(w)) {
      if (liesOn(paintedRect(e), box)) found.add(e);
      return;
    }
    final r = e.renderObject;
    if (w is RichText &&
        r is RenderParagraph &&
        r.hasSize &&
        !isUnseen(e, r) &&
        r.text.toPlainText().trim().isNotEmpty &&
        liesOn(ownRect(e), box)) {
      found.add(e);
    }
    e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}
