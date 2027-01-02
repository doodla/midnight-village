import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import '../../test_screens/end_board_pages.dart';
import '../../test_screens/shell_fixtures.dart';
import '../../test_screens/table_fixtures.dart';
import '../helpers/outcome_samples.dart';
import '../helpers/still_screen.dart' show recordWork;

// One forced parent refresh, unchanged data. Count builds, not elapsed
// time or paints. These counts come from the same fixtures on d53d13c.
// Allow changes in the tree while keeping builds at least 15%
// below the original count on every screen.
const _released = {
  'lobby': 729,
  'card': 336,
  'night': 623,
  'talk': 475,
  'vote': 484,
  'results': 452,
};

void main() {
  testWidgets('clock ticks leave the held Minion card alone', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final phone = await pumpNightTeamHeld(
      tester,
      'me_choose_prompt_minion',
      copied: true,
    );
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    List<int?> seconds() => [
      for (final clock in tester.widgetList<ClockTick>(find.byType(ClockTick)))
        clock.countdown?.secondsNow,
    ];
    final before = seconds();
    final card = tester.renderObject(find.byType(HeldFace));
    final work = await recordWork(() async {
      for (var i = 0; i < 30; i++) {
        await tester.binding.delayed(const Duration(milliseconds: 100));
        phone.waited += const Duration(milliseconds: 100);
        if (tester.binding.hasScheduledFrame) await tester.pump();
      }
    });
    expect(seconds(), [for (final was in before) was! - 3]);
    expect(tester.renderObject(find.byType(HeldFace)), same(card));
    expect(work.painted, isNotEmpty, reason: 'the clock must tick');
    expect(work.painted.where((r) => r == card).length, 0);
  });

  for (final (label, root, show)
      in <(String, Type, Future<void> Function(WidgetTester))>[
        ('lobby', AtTableScreen, pumpTableHostNine),
        ('card', TableShell, pumpYourCardReady),
        ('night', TableShell, pumpNightNine),
        ('talk', TableShell, pumpTalkTenAllReady),
        ('vote', TableShell, pumpVoteTenHalfVoted),
        (
          'results',
          EndBoardView,
          (t) => pumpEndBoard(t, recordedResults('results')),
        ),
      ]) {
    testWidgets('unchanged artwork survives a $label refresh', (tester) async {
      await show(tester);
      final parent = tester.element(find.byType(root));
      await tester.pump();
      final work = await recordWork(() async {
        parent.markNeedsBuild();
        await tester.pump();
      });
      final builds = work.rebuilt.length;
      debugPrint('$label refresh rebuilt $builds widgets');
      expect(builds, greaterThan(0));
      expect(
        builds,
        lessThanOrEqualTo(_released[label]! * .85),
        reason: '$label rebuilt $builds widgets with unchanged inputs',
      );
    });
  }
}
