import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/feel/parted_screen.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import '../../../helpers/outcome_samples.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';
import '../../../helpers/still_screen.dart';

// Eight seats through the real shell. Count the work of the intermediate
// frames after both screens have mounted. The machine's speed is immaterial.
Map<String, dynamic> _eight(String sample) {
  final me = recordedMe(sample);
  return sheet.tableOf(me, add: 8 - (me['players'] as List).length);
}

bool _within(RenderObject object, RenderObject parent) {
  for (RenderObject? at = object; at != null; at = at.parent) {
    if (at == parent) return true;
  }
  return false;
}

void main() {
  for (final (turn, from, to, screen, length) in [
    (
      SkyTurn.dawn,
      'me_choose_prompt_seer',
      'me_discussion_choose_seer',
      TalkScreen,
      Motion.dawn,
    ),
    (
      SkyTurn.afternoon,
      'me_talk_ready',
      'me_voting_unpicked',
      VoteScreen,
      Motion.voteOpens,
    ),
    (SkyTurn.dusk, 'me_voting_locked', null, EndBoardView, Motion.voteEnds),
  ]) {
    testWidgets(
      '${turn.name} at eight seats moves the sky without redrawing the game',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final results = recordedResults('results_doppelganger');
        final s = await ShellSetup.pump(
          tester,
          _eight(from),
          learned: Cue.values.toSet(),
          before: (s) {
            if (turn == SkyTurn.dawn) s.answerNightResultsSeen();
            if (turn == SkyTurn.dusk) s.answerResults(results);
          },
        );
        await s.settle(tester);
        s.answerMe(
          to == null
              ? resultsMeFor(results, viewer: 'Ben', host: 'Ana')
              : _eight(to),
        );
        s.resume();
        for (var i = 0; i < 40 && find.byType(screen).evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 5));
        }
        expect(find.byType(screen), findsOneWidget);
        await tester.pump();
        final stage = find.byType(SkyStage);
        expect(tester.widget<SkyStage>(stage).turn, turn);
        final sky = tester.renderObject(stage);
        final letter = turn == SkyTurn.dawn
            ? tester.renderObject(
                find.descendant(
                  of: find.byType(CustomSingleChildLayout),
                  matching: find.byType(HeldFace),
                ),
              )
            : null;
        final board = tester.renderObject(find.byType(screen));
        const step = Duration(milliseconds: 16);
        // Once the last staggered row has folded, and before the dawn breaks.
        const fromSky = Duration(milliseconds: 600);
        final untilSky = Motion.dawn * Motion.dayBreaks.begin;
        expect(untilSky - fromSky, greaterThan(step));
        // The end board stands while its sky still moves: in the dusk, from
        // the frame after its first to its header's first.
        final fromBoard = Motion.endStand + step;
        final untilBoard = Motion.endHeader;
        expect(untilBoard - fromBoard, greaterThan(step * 10));
        // The one frame that takes the set sun off the stage draws it anew.
        final sunGone = Motion.voteEnds * Motion.sunSets.end;
        var standing = 0;
        var frames = 0, builds = 0, paints = 0, letterPaints = 0;
        for (var at = step; at < length; at += step) {
          final work = await recordWork(() => tester.pump(step));
          frames++;
          builds += work.rebuilt.length;
          paints += work.painted.length;
          if (letter != null && work.painted.contains(letter)) letterPaints++;
          // The board stands: it and the folding vote are moved as layers,
          // neither built nor painted again. Only the leaving clock ticks,
          // and the sky takes its set sun off the stage, once.
          if (turn == SkyTurn.dusk && at > fromBoard && at < untilBoard) {
            standing++;
            final rebuilt = work.rebuilt.where(
              (e) => e.findAncestorWidgetOfExactType<ClockTick>() == null,
            );
            final painted = work.painted.where(
              (r) =>
                  !_within(r, sky) &&
                  r is! RenderPartedScreen &&
                  r is! RenderRepaintBoundary,
            );
            if (at >= sunGone && at < sunGone + step) {
              expect(
                rebuilt.where(
                  (e) => e.findAncestorWidgetOfExactType<SkyStage>() == null,
                ),
                isEmpty,
                reason: 'at $at',
              );
              expect(
                painted.where((r) => _within(r, board)),
                isEmpty,
                reason: 'the board painted again at $at',
              );
            } else {
              expect(rebuilt, isEmpty, reason: 'at $at');
              expect(painted, isEmpty, reason: 'at $at');
            }
          }
          // After the outgoing screen has folded and before the incoming
          // screen rises, the disc moves on its layer. Only the sky's lights
          // (dawn) have anything new to paint.
          if (turn != SkyTurn.dusk && at >= fromSky && at < untilSky) {
            expect(work.rebuilt, isEmpty, reason: 'at $at');
            expect(
              work.painted.where((r) => !_within(r, sky)),
              isEmpty,
              reason: 'at $at',
            );
            if (turn == SkyTurn.afternoon) {
              expect(work.painted, isEmpty, reason: 'at $at');
            }
          }
        }
        if (turn == SkyTurn.dusk) expect(standing, greaterThan(10));
        expect(
          letterPaints,
          lessThanOrEqualTo(1),
          reason: 'the card moves as one picture',
        );
        // ignore: avoid_print
        print(
          '${turn.name}: $frames ticks, $builds builds, $paints paint visits',
        );
        await s.close(tester);
      },
    );
  }
}
