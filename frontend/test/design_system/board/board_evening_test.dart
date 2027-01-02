import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_light.dart';

import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

/// Several games of one evening on the one board.
void main() {
  final ground = find.byType(BoardGround, skipOffstage: false);

  /// The hours the ground is asked for and drawn in, each as it changes.
  Future<List<BoardHour>> hours(WidgetTester tester, BoldHarness board) async {
    final seen = <BoardHour>[];
    for (var i = 0; i < 120; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      for (final paint in tester.widgetList<CustomPaint>(
        find.byType(CustomPaint),
      )) {
        if (paint.painter case MoonWay(:final to) when seen.lastOrNull != to) {
          seen.add(to);
        }
      }
    }
    return seen;
  }

  for (final waits in [false, true]) {
    for (final left in [BoardHour.night, BoardHour.day, BoardHour.sunset]) {
      testWidgets('the ${left.name} the last game left is not the next '
          'night\'s: it begins at dusk again, on the same board'
          '${waits ? ', from its wait on' : ''}', (tester) async {
        final board = BoldHarness(recordedMe('me_choose_prompt_seer'));
        await board.pump(tester);
        await board.settle(tester);
        final state = tester.state(ground);
        for (final hour in BoardHour.values.skip(1).take(left.index)) {
          await board.tell(tester, () => board.hour = hour);
          await hours(tester, board);
        }
        await board.tell(tester, () => board.away = true);
        await tester.pump();
        expect(find.byType(BoardGround), findsNothing);

        board
          ..stills = 0
          ..hour = null
          ..game = 'second'
          ..waiting = waits;
        await board.tell(tester, () => board.away = false);
        // The sunset goes on into the dusk, as any hour into the next.
        final from = [if (left == BoardHour.sunset) left, BoardHour.dusk];
        if (waits) {
          expect(await hours(tester, board), from);
          await board.tell(tester, () => board.waiting = false);
        }
        expect(await hours(tester, board), [
          ...waits ? [BoardHour.dusk] : from,
          BoardHour.night,
        ]);
        await board.settle(tester);
        expect(tester.state(ground), same(state));
      });
    }
  }

  testWidgets(
    'the next game\'s dusk is taken in between the games: it is there '
    'by the third frame',
    (tester) async {
      final board = BoldHarness(recordedMe('me_choose_prompt_seer'));
      await board.pump(tester);
      await board.settle(tester);
      await board.tell(tester, () => board.away = true);
      await board.unpack(tester, away: true);
      board
        ..asked.late = '/board/'
        ..hour = null
        ..game = 'second';
      await board.tell(tester, () => board.away = false);
      // The stage says so, the board follows, and its light is the other.
      await tester.pump();
      await tester.pump();
      final way = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<MoonWay>();
      expect(way.single.to, BoardHour.dusk);
      board.asked.letCome();
      await board.unpack(tester);
      await away(tester);
    },
  );

  testWidgets('back on the board in the same game: the night still stands', (
    tester,
  ) async {
    final board = BoldHarness(recordedMe('me_choose_prompt_seer'));
    await board.pump(tester);
    await board.settle(tester);
    await board.tell(tester, () => board.away = true);
    await tester.pump();
    board.stills = 0;
    await board.tell(tester, () => board.away = false);
    expect(await hours(tester, board), [BoardHour.night]);
    expect(board.stills, 1, reason: 'told once as it comes');
  });

  testWidgets('left and come back to while the lamp swings: no picture is read '
      'and nothing said to stand still until it hangs', (tester) async {
    final board = BoldHarness(
      recordedMe('me_choose_prompt_seer'),
      hour: BoardHour.dusk,
    );
    await board.pump(tester);
    await board.settle(tester);
    board
      ..stills = 0
      ..asked.paths.clear();
    LanternSwing lamp() => tester
        .widgetList<Flow>(find.byType(Flow, skipOffstage: false))
        .map((flow) => flow.delegate)
        .whereType<LanternSwing>()
        .single;
    await board.tell(tester, () => board.hour = BoardHour.night);
    // Until the night's light is all there: the last of it lets the dusk go.
    for (var i = 0; !lamp().way.isAnimating || lamp().way.value < 0.5; i++) {
      if (i == 200) fail('the lamp never swung');
      await tester.pump(const Duration(milliseconds: 50));
    }
    await board.tell(tester, () => board.away = true);
    await tester.pump(const Duration(milliseconds: 16));
    await board.tell(tester, () => board.away = false);
    for (var i = 0; lamp().way.isAnimating; i++) {
      if (i == 200) fail('the lamp never hung still');
      expect(board.stills, 0);
      expect(board.asked.board.where((file) => file.contains('day')), isEmpty);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await board.settle(tester);
    expect(board.stills, 1);
  });
}
