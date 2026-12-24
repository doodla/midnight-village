import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/features/game/domain/end_board.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/domain/own_line.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_words.dart';

import '../../../helpers/end_board_plans.dart';
import '../../../helpers/end_board_pump.dart';
import '../../../helpers/end_board_rules.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/own_line_drawn.dart';
import '../../../helpers/test_fonts.dart';

// The end board at rest on every recorded game, for every seat, as the host and
// as a guest (whose foot also says who starts the next game): the one line over
// the foot, and what the foot leaves of the hanged and their votes
// (docs/specs/frontend/end-board.md, section 3, rule 9, and section 3a).
//
// Each text size is a part, one test file each
// (`end_own_line_sweep_1of3_test.dart` ...), which run side by side.

/// [plan] as it would be with no line in the foot, all its room the board's.
EndBoardPlan _withoutLine(
  WidgetTester tester,
  Map<String, dynamic> results, {
  required int viewer,
  required Size screen,
  required bool host,
}) {
  final context = tester.element(find.byType(EndBoardWindow));
  final words = EndWords.of(context);
  final outcome = outcomeOf(results);
  final window = tester.getRect(find.byType(EndBoardWindow));
  final tall = EndMetrics.tallness(screen.height);
  final line =
      Space.xxs +
      drawnLine(tester).height +
      Space.xs -
      (Space.sm + (Space.lgPlus - Space.sm) * tall);
  final type = words.type;
  return planEndBoard(
    outcome: outcome,
    viewerId: outcome.seats[viewer].id,
    isHost: host,
    hostName: host ? null : outcome.seats.first.name,
    screen: screen,
    boardTop: window.top + EndMetrics.roof,
    viewHeight: drawnPlan(tester).viewHeight + line,
    nameLine: words.line(type.name),
    roleLine: words.line(type.tag),
    wordLine: words.line(type.tag),
    wordLeast: words.least(type.tag),
    measure: words.measure,
  );
}

/// The vote's dead whose card [plan] does not show whole as it first rests.
Iterable<String> _hangedCut(EndBoardPlan plan) {
  final top = plan.scrolls ? plan.initialScroll : 0.0;
  final foot = top + plan.viewHeight - (plan.scrolls ? EndMetrics.lip : 0);
  return [
    for (final c in plan.cards)
      if (c.hanged &&
          !c.pickedByHunter &&
          (c.leaned.top < top - 0.5 || c.leaned.bottom > foot + 0.5))
        c.name,
  ];
}

const _votesOn = 'the votes on ';

/// What of the hanged [plan] shows as it first rests: each one's card, and
/// each vote on it, whole.
Set<String> _hangedSeen(EndBoardPlan plan) {
  final top = plan.scrolls ? plan.initialScroll : 0.0;
  final foot = top + plan.viewHeight - (plan.scrolls ? EndMetrics.lip : 0);
  bool whole(Rect r) => r.top >= top - 0.5 && r.bottom <= foot + 0.5;
  return {
    for (final c in plan.cards)
      if (c.hanged) ...{
        if (whole(c.rect)) c.name,
        for (final t in c.tags)
          if (whole(t.rect)) '$_votesOn${c.name}',
      },
  };
}

/// Whether every opening of [plan] that shows a vote on [who] whole hides a
/// name it now shows, cuts through one, or cuts a hanged player's card: rule 9
/// has the votes give way.
bool _votesCostAName(EndBoardPlan plan, String who) {
  final seen = plan.viewHeight - EndMetrics.lip;
  bool whole(double s, Rect r) => r.top >= s && r.bottom <= s + seen;
  final kept = [
    for (final c in plan.cards) ...[
      if (!c.noOne && whole(plan.initialScroll, c.nameRect)) c.nameRect,
      if (c.hanged && !c.pickedByHunter) c.leaned,
    ],
  ];
  final tags = plan.cards.firstWhere((c) => c.hanged && c.name == who).tags;
  final most = plan.boardHeight - plan.viewHeight;
  final shown = [
    for (var s = 0.0; s < most; s += 0.25) s,
    most,
  ].where((s) => tags.any((t) => whole(s, t.rect)));
  return shown.every(
    (s) =>
        kept.any((r) => !whole(s, r)) ||
        plan.cards.any(
          (c) => [
            s,
            s + seen,
          ].any((e) => c.nameSet.top < e - 0.02 && c.nameSet.bottom > e + 0.02),
        ),
  );
}

/// How many parts the text sizes are dealt over.
const endOwnLineSweepParts = 3;

/// The `main` of part [part] (1 to [endOwnLineSweepParts]).
void runEndOwnLineSweep(int part) {
  setUpAll(loadAppFonts);
  final told = toldResults();

  for (final (i, scale) in [1.0, 1.3, 1.6].indexed) {
    if (i % endOwnLineSweepParts != part - 1) continue;
    for (final size in endScreens) {
      for (final host in [true, false]) {
        final who = host ? 'the host' : 'a guest';
        testWidgets(
          '$size at text $scale, $who: the line is whole and in view on '
          'every recorded game, and hides nothing of the hanged but votes a '
          'name needs the room of; their cards are whole, and votes that do '
          'not fit are cut by the foot, never out of sight',
          (tester) async {
            onPhone(tester, size);
            final listed = _lost[(size, scale, host)] ?? const <String>{};
            final lost = <String>{}, cut = <String>{}, outOfSight = <String>{};
            for (final MapEntry(key: name, value: results) in told.entries) {
              for (final (i, seat) in outcomeOf(results).seats.indexed) {
                final why = '$name, ${seat.name}';
                await tester.pumpWidget(const SizedBox());
                await pumpEndBoardOn(
                  tester,
                  results,
                  viewer: i,
                  scale: scale,
                  host: host,
                );
                expect(tester.takeException(), isNull, reason: why);
                final paper = tester.getRect(ownLineBox.first);
                final window = tester.getRect(find.byType(EndBoardWindow));
                expect(ownLineSeen(tester), 1, reason: why);
                expect(
                  paper.top,
                  greaterThanOrEqualTo(window.bottom),
                  reason: why,
                );
                expect(paper.left, greaterThanOrEqualTo(Space.sm), reason: why);
                expect(
                  paper.right,
                  lessThanOrEqualTo(size.width - Space.sm + 0.01),
                  reason: why,
                );
                if (drawnLine(tester).kind != OwnLineKind.stayed) {
                  expectNowIsYours(tester, why);
                }
                expect(inOwnLine(find.byType(PaperPiece)), findsNothing);
                final gone = _hangedSeen(
                  _withoutLine(
                    tester,
                    results,
                    viewer: i,
                    screen: size,
                    host: host,
                  ),
                ).difference(_hangedSeen(drawnPlan(tester)));
                lost.addAll(gone.map((what) => '$name: $what'));
                for (final what in gone) {
                  if (listed.contains('$name: $what')) continue;
                  expect(what, startsWith(_votesOn), reason: why);
                  expect(
                    _votesCostAName(
                      drawnPlan(tester),
                      what.substring(_votesOn.length),
                    ),
                    isTrue,
                    reason: '$why: $what would hide no name',
                  );
                }
                cut.addAll(
                  _hangedCut(drawnPlan(tester)).map((who) => '$why: $who'),
                );
                outOfSight.addAll(
                  votesOutOfSight(
                    drawnPlan(tester),
                  ).map((what) => '$why: $what'),
                );
              }
            }
            expect(cut, isEmpty);
            expect(outOfSight, isEmpty);
            expect(lost, containsAll(listed));
          },
        );
      }
    }
  }
}

/// What the line does hide of the hanged as the board first rests, on each
/// phone at each text size, for the host (true) and for a guest: the votes of
/// these games only just fitted under their card without it (and any that give
/// way to a name, [_votesCostAName]). The foot cuts the first of them, and a
/// scroll shows the rest; the hanged card itself is never hidden.
final _lost = <(Size, double, bool), Set<String>>{
  (const Size(360, 640), 1.0, true): {'results_ten_moved: the votes on Jo'},
  (const Size(360, 640), 1.0, false): {'results_ten_moved: the votes on Jo'},
  (const Size(360, 640), 1.3, true): {
    'results: the votes on Fin',
    'results_doppelganger_drunk: the votes on Cleo',
    'results_doppelganger_insomniac: the votes on Cleo',
    'results_doppelganger_robber: the votes on Ana',
    'results_hunter_chain: the votes on Fin',
    'results_left: the votes on Fin',
    'results_marked: the votes on Fin',
    'results_practice: the votes on Scarecrow',
    'results_tanner: the votes on Dev',
    'results_tie: the votes on Dev',
  },
  (const Size(360, 640), 1.3, false): {
    'results_doppelganger_troublemaker: the votes on Esme',
    'results_minion_no_werewolves: the votes on Cleo',
    'results_practice: the votes on Scarecrow',
    'results_tanner_alone: the votes on Dev',
    'results_ten_moved: the votes on Jo',
    'results_tie: the votes on Dev',
    'results_werewolves_win: the votes on Fin',
  },
  (const Size(360, 640), 1.6, true): {
    'results_doppelganger: the votes on Cleo',
    'results_five: the votes on Cleo',
    'results_no_one_ties: the votes on Dev',
    'results_practice: the votes on Scarecrow',
    'results_three_players: the votes on Ana',
  },
  (const Size(360, 640), 1.6, false): {
    'results_doppelganger: the votes on Cleo',
    'results_five: the votes on Cleo',
    'results_no_one_ties: the votes on Dev',
    'results_practice: the votes on Scarecrow',
    'results_three_players: the votes on Ana',
  },
  (const Size(360, 780), 1.3, false): {
    'results: the votes on Fin',
    'results_hunter_chain: the votes on Fin',
    'results_left: the votes on Fin',
    'results_marked: the votes on Fin',
  },
  (const Size(360, 780), 1.6, true): {
    'results: the votes on Fin',
    'results_hunter_chain: the votes on Fin',
    'results_left: the votes on Fin',
    'results_marked: the votes on Fin',
    'results_tanner: the votes on Dev',
    'results_tanner_alone: the votes on Dev',
  },
  (const Size(360, 780), 1.6, false): {
    'results_doppelganger_drunk: the votes on Cleo',
    'results_doppelganger_insomniac: the votes on Cleo',
    'results_doppelganger_robber: the votes on Ana',
    'results_doppelganger_troublemaker: the votes on Esme',
    'results_minion_no_werewolves: the votes on Cleo',
    'results_moved_dead_card: the votes on Ben',
    'results_tanner_alone: the votes on Dev',
    'results_tie: the votes on Dev',
    'results_werewolves_win: the votes on Fin',
  },
  (const Size(390, 844), 1.6, true): {
    'results_hunter_chain: the votes on Fin',
    'results_ten_moved: the votes on Jo',
  },
  (const Size(390, 844), 1.6, false): {
    'results: the votes on Fin',
    'results_left: the votes on Fin',
    'results_marked: the votes on Fin',
  },
};
