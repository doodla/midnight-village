import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_window.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart';
import 'package:midnight_village/features/game/presentation/end/end_night.dart';
import 'package:midnight_village/features/game/presentation/end/end_night_links.dart';
import 'package:midnight_village/features/game/presentation/end/end_own_line.dart';

/// What "Go on" covers at the step on screen, read off the screen as drawn
/// (docs/specs/frontend/end-board.md, section 8): a card on the board (its
/// name and strip are on it), a middle card in the foot, a link, a control.
List<String> cueFaults(WidgetTester tester) {
  final night = tester
      .widget<EndNightScope>(find.byType(EndNightScope))
      .notifier!;
  final cue = tester.getRect(find.byKey(night.cueKey));
  final foot = find.byType(EndFootBand);
  final window = tester.getRect(find.byType(EndBoardWindow));
  final seen = Rect.fromLTRB(
    window.left,
    window.top,
    window.right,
    tester.getRect(foot).top - EndMetrics.lip,
  );
  Iterable<Rect> drawn(Finder inside, Type type) => [
    for (final e
        in find.descendant(of: inside, matching: find.byType(type)).evaluate())
      // The player's own line, with its small cards, is away at night.
      if (e.findAncestorWidgetOfExactType<EndOwnLine>() == null)
        tester.getRect(find.byWidget(e.widget)),
  ];
  final on = cue.deflate(0.5);
  final threads = [
    for (final e in find.byType(NightLinks).evaluate())
      for (final l in (e.widget as NightLinks).linksNow())
        for (final p in l.link.route.sample(60))
          (e.findRenderObject()! as RenderBox).localToGlobal(p),
  ];
  return [
    for (final r in drawn(find.byType(NightBoard), BoardCard))
      if (r.overlaps(seen) && r.intersect(seen).overlaps(on))
        '"Go on" $cue covers a card $r',
    for (final r in drawn(foot, BoardCard))
      if (r.overlaps(on)) '"Go on" $cue covers a middle card $r',
    for (final r in drawn(foot, PaperScrap))
      if (r.overlaps(on)) '"Go on" $cue covers a control $r',
    if (threads.any(cue.inflate(3).contains)) '"Go on" $cue covers a link',
  ];
}
