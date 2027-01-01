// The end board a change of screen starts to take away, back before it has
// gone: its reveal stood still meanwhile, and goes on from there; or, touched
// as it comes back, is over, with no knock left to feel.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_reveal.dart';
import 'package:midnight_village/features/game/presentation/shell/table_changes.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/outcome_samples.dart';

const _ms = Duration(milliseconds: 1);

void main() {
  for (final touched in [false, true]) {
    testWidgets('a reveal whose board comes back '
        '${touched ? 'and is touched is over' : 'goes on where it stood'}', (
      tester,
    ) async {
      var buzzes = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') buzzes++;
          return null;
        },
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final outcome = outcomeOf(recordedResults('results'));
      final board = EndBoardView(
        outcome: outcome,
        viewerId: outcome.seats.first.id,
        isHost: false,
        hostName: 'Ana',
        onPlayAgain: () {},
        onLeave: () {},
        reveal: true,
      );
      Future<void> show(String stage) => tester.pumpWidget(
        MaterialApp(
          theme: skinTheme(SkinId.fallback.skin),
          home: SceneSwitcher<String>(
            stage: stage,
            changeBetween: (_, _) => PhaseChange(
              'play_again',
              lasts: TableChanges.playAgain.lasts,
              beats: TableChanges.playAgain.beats,
            ),
            child: stage == 'end' ? board : const SizedBox.expand(),
          ),
        ),
      );
      EndRevealDriver? driver() =>
          tester.widget<EndRevealScope>(find.byType(EndRevealScope)).driver;

      await show('end');
      final reveal = driver()!;
      await tester.pump(reveal.reveal!.knocks.first + _ms * 20);
      expect(buzzes, 1);
      await show('table');
      final stood = reveal.now;
      await tester.pump(_ms * 200);
      expect(reveal.now, stood);

      await show('end');
      await tester.pump(_ms * 50);
      if (touched) await pressAtLikeAFinger(tester, const Offset(195, 300));
      var at = stood;
      for (var i = 0; i < 60; i++) {
        await tester.pump(_ms * 100);
        expect(reveal.now, greaterThanOrEqualTo(at), reason: 'never again');
        at = reveal.now;
      }
      await tester.pumpAndSettle();
      expect(driver(), isNull, reason: 'settled');
      expect(buzzes, touched ? 1 : reveal.reveal!.knocks.length);
      if (touched) {
        expect(reveal.now, stood);
      } else {
        expect(reveal.now, greaterThan(stood));
      }
    });
  }
}
