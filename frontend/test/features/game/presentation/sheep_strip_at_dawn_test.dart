import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../design_system/night/sheep_harness.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/shell_setup.dart';

/// A finger on the strip of the own paper under the sheep as the night ends: a
/// hold there is the card's, kept through the dawn like any other; a tap that
/// the night ends under is nobody's.

const _ms = Duration(milliseconds: 1);

Finder get _face => find.byType(HeldFace);

Future<ShellSetup> _night(WidgetTester tester, {required bool still}) async {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: still);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_mason'),
    learned: Cue.values.toSet(),
  );
  await s.settle(tester);
  s.answerPost('/night-results/seen/', 'game/night_results_seen');
  return s;
}

void _dawn(ShellSetup s) {
  final talk = recordedMe('me_discussion_choose_mason');
  s.answerMe(talk);
  s.ws.addServerEvent(GameEvents.ownView(talk));
  s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
}

Future<void> _runs(WidgetTester tester, ShellSetup s, int ms) async {
  for (var t = 0; t < ms; t += 10) {
    s.waited += _ms * 10;
    await tester.pump(_ms * 10);
  }
}

void main() {
  for (final still in [false, true]) {
    testWidgets('a hold on the strip keeps the card through the dawn, and '
        'covers it on the lift (reduce motion: $still)', (tester) async {
      final s = await _night(tester, still: still);
      final finger = await tester.startGesture(sheepsStrip(tester).first);
      await _runs(tester, s, 600);
      expect(_face, findsOneWidget);
      expect(sheepsEnd(tester), 0);
      final before = tester.getRect(_face);
      _dawn(s);
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        await _runs(tester, s, 200);
        expect(_face, findsOneWidget, reason: '$i');
        expect(tester.getRect(_face).topLeft, before.topLeft);
      }
      expect(find.byType(TalkScreen), findsOneWidget);
      expect(
        find.descendant(of: _face, matching: find.text('Fin')),
        findsOneWidget,
      );
      await finger.up();
      await _runs(tester, s, 500);
      expect(_face, findsNothing);
      await s.close(tester);
    });

    testWidgets('a finger just down on the strip, or the sheep itself, as the '
        'night ends opens nothing (reduce motion: $still)', (tester) async {
      for (final body in [false, true]) {
        final s = await _night(tester, still: still);
        final finger = await tester.startGesture(
          body ? sheepPlaces(tester).first.center : sheepsStrip(tester).first,
        );
        // Past the time a tap says it is down, before a hold.
        await _runs(tester, s, 110);
        _dawn(s);
        while (find.byType(TalkScreen).evaluate().isEmpty) {
          await tester.pump();
        }
        await finger.up();
        await _runs(tester, s, 1000);
        expect(_face, findsNothing);
        await s.close(tester);
      }
    });
  }
}
