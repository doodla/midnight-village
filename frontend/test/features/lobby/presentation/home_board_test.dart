import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/board_host.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';

import '../../../helpers/shell_setup.dart';

/// The painted board in the app's home: with the switch off nothing of it, with
/// it on one host over every screen.
void main() {
  Future<void> rest(WidgetTester tester) async {
    for (var round = 0; round < 3; round++) {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
      }
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }

  for (final bold in const [false, true]) {
    testWidgets(
      bold ? 'on: one board for the whole evening' : 'off: no board',
      (tester) async {
        NightScreen.debugBold = bold;
        addTearDown(() => NightScreen.debugBold = null);
        final s = await ShellSetup.pump(
          tester,
          recordedMe('me_choose_prompt_seer'),
          learned: {...Cue.values},
          appRoutes: true,
          before: (s) =>
              s.answerPost('/night-results/seen/', 'game/night_results_seen'),
        );
        await rest(tester);
        final ground = find.byType(BoardGround, skipOffstage: false);
        expect(find.byType(BoardHost), bold ? findsOneWidget : findsNothing);
        expect(find.byType(BoldNight), bold ? findsOneWidget : findsNothing);
        expect(
          ground.hitTestable(),
          findsNothing,
          reason: 'a stage lies over it',
        );
        expect(ground, bold ? findsOneWidget : findsNothing);
        final state = bold ? tester.state(ground) : null;

        // The dawn, on a screen with a ground of its own.
        s
          ..answerMe(recordedMe('me_discussion_choose_seer'))
          ..resume();
        await rest(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(BoldNight), findsNothing);
        expect(find.byType(BoardGround), findsNothing);
        if (bold) expect(tester.state(ground), same(state));
        await s.close(tester);
      },
    );
  }
}
