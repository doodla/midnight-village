import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/card_back_paper.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/text_backing.dart';

import 'screen_sweep.dart';

/// The rule for every state that draws a [NightBoard]: the Seer's "or" lies
/// on no card back and no name's words, its paper included. A held face
/// lies over the board on purpose, only while held.
List<String> nightBoardProblems(WidgetTester tester, Size screen) {
  final board = find.byType(NightBoard);
  if (board.evaluate().isEmpty) return const [];
  final labels = find.descendant(
    of: board,
    matching: find.byWidgetPredicate(
      (w) => w is TextBacking && w.id == NightCopy.seerOr,
      description: 'the Seer\'s "or"',
    ),
  );
  final own = labels.evaluate().where((e) {
    var inside = false;
    e.visitAncestorElements((a) {
      inside = a.widget is FaceDownCard || a.widget is HeldFace;
      return !inside;
    });
    return !inside;
  }).toList();
  if (own.isEmpty) return const [];
  // What a player reads and taps: each card's back as drawn (turned with
  // it), and the words of every name and caption under a card.
  final cards = find.descendant(
    of: board,
    matching: find.byType(CardBackPaper),
  );
  final names = find.descendant(
    of: find.descendant(of: board, matching: find.byType(FaceDownCard)),
    matching: find.byType(RichText),
  );
  final tags = find.byElementPredicate(own.contains);
  return [
    for (final apart in [
      Apart.from('a board label on a card', tags, cards),
      Apart.from('a board label on a name', tags, names),
    ])
      for (final problem in apartProblems(apart))
        '$problem. Fix: give the label its paper\'s room in BoardLayout.solve '
            '(frontend/lib/design_system/night/board_layout.dart)',
  ];
}
