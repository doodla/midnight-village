import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/primitives/notice.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_window.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart';
import 'package:midnight_village/features/game/presentation/end/end_marked_again.dart';
import 'package:midnight_village/features/game/presentation/end/end_night.dart';
import 'package:midnight_village/features/game/presentation/end/end_night_links.dart';
import 'package:midnight_village/features/game/presentation/end/end_own_line.dart';

import 'reach.dart' show fingerSide, hitArea;

/// What is wrong with where "Go on" lies at the step on screen, read off the
/// screen as drawn (docs/specs/frontend/end-board.md, section 8). All that
/// takes the finger, not its paper alone, lies in the foot (the board's window
/// takes what is over it), 48 both ways, and on nothing: a card on the board
/// (its name and strip are on it), a link, a middle card, the refusal's words,
/// a control, a guest's slip while it is shown.
List<String> cueFaults(WidgetTester tester) {
  final box = tester.renderObject<RenderBox>(
    find.descendant(
      of: find.byType(NightCue),
      matching: find.byType(GestureDetector),
    ),
  );
  final cue = box.localToGlobal(Offset.zero) & box.size;
  final foot = find.byType(EndFootBand);
  final footAt = tester.getRect(foot);
  final window = tester.getRect(find.byType(EndBoardWindow));
  final seen = Rect.fromLTRB(
    window.left,
    window.top,
    window.right,
    footAt.top - EndMetrics.lip,
  );
  bool shown(Element e) {
    // The player's own line, with its small cards, is away at night.
    var there = e.widget is! EndOwnLine;
    e.visitAncestorElements((a) {
      there = switch (a.widget) {
        EndOwnLine() || NightCue() => false,
        Visibility(:final visible) => visible,
        _ => true,
      };
      return there && a.widget is! EndFootBand;
    });
    return there;
  }

  // Round all of a piece that lies turned.
  Rect round(Element e) {
    final r = e.renderObject! as RenderBox;
    return MatrixUtils.transformRect(
      r.getTransformTo(null),
      Offset.zero & r.size,
    );
  }

  Iterable<Rect> drawn(Finder inside, Type type) => [
    for (final e
        in find.descendant(of: inside, matching: find.byType(type)).evaluate())
      if (shown(e)) round(e),
  ];
  final on = cue.deflate(0.5);
  final hit = hitArea(box);
  final threads = [
    for (final e in find.byType(NightLinks).evaluate())
      for (final l in (e.widget as NightLinks).linksNow())
        for (final p in l.link.route.sample(60))
          (e.findRenderObject()! as RenderBox).localToGlobal(p),
  ];
  return [
    if (on.expandToInclude(footAt) != footAt)
      '"Go on" $cue reaches past the foot $footAt',
    if (hit.shortestSide < fingerSide - 0.5)
      '"Go on" $cue takes a finger at $hit, under $fingerSide',
    for (final r in drawn(find.byType(NightBoard), BoardCard))
      if (r.overlaps(seen) && r.intersect(seen).overlaps(on))
        '"Go on" $cue covers a card $r',
    for (final (type, what) in const [
      (BoardCard, 'a middle card'),
      (Notice, 'the refusal'),
      (PaperScrap, 'a control'),
      (PrimaryButton, 'Play again'),
      (MarkedAgain, 'the marked Play again'),
      (PaperSlip, 'the slip'),
    ])
      for (final r in drawn(foot, type))
        if (r.overlaps(on)) '"Go on" $cue covers $what $r',
    if (threads.any(cue.inflate(3).contains)) '"Go on" $cue covers a link',
  ];
}
