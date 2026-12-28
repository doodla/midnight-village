import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import '../../test_screens/end_board_pages.dart';
import '../../test_screens/shell_fixtures.dart';
import '../../test_screens/table_fixtures.dart';
import '../helpers/outcome_samples.dart';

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
      var builds = 0;
      final old = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (e, built) {
        old?.call(e, built);
        builds++;
      };
      try {
        parent.markNeedsBuild();
        await tester.pump();
      } finally {
        debugOnRebuildDirtyWidget = old;
      }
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
