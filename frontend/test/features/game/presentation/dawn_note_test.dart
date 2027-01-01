import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/shell_setup.dart';

final _card = find.byType(HeldFace);
final _note = find.byType(SealedNote);
final _report = find.byType(MyNightPanel);

Future<ShellSetup> _dawn(WidgetTester tester, bool still) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_insomniac'),
    learned: Cue.values.toSet(),
    disableAnimations: still,
  );
  await s.settle(tester);
  final talk = recordedMe('me_discussion_choose_insomniac');
  s
    ..answerPost('/night-results/seen/', 'game/night_results_seen')
    ..answerMe(talk);
  s.ws.addServerEvent(GameEvents.ownView(talk));
  s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
  await s.settle(tester);
  await tester.pump(const Duration(seconds: 3));
  await s.settle(tester);
  expect(_card, findsOneWidget);
  expect(_note, findsOneWidget);
  expect(_report, findsNothing);
  expect(s.posts('/night-results/seen/'), 0);
  return s;
}

void main() {
  for (final still in [false, true]) {
    final motion = still ? 'reduced motion' : 'motion';
    testWidgets('first hold shows My night above the dawn card, $motion', (
      tester,
    ) async {
      final s = await _dawn(tester, still);
      try {
        final finger = await tester.startGesture(tester.getCenter(_note));
        await tester.pump(HoldToReveal.holdDelay);
        await tester.pump(fingerFrame);
        // A panel in the tree behind the opaque dawn card cannot be read.
        expect(_card, findsNothing);
        expect(_report, findsOneWidget);
        const held = Duration(milliseconds: 1500);
        await tester.pump(held - HoldToReveal.holdDelay - fingerFrame);
        expect(_report, findsOneWidget);
        await finger.up(timeStamp: held);
        await tester.pump();
        expect(_report, findsNothing);
        await s.settle(tester);
        expect(_card, findsNothing);
        expect(s.posts('/night-results/seen/'), 1);
        expect(s.posts('/ready/'), 0);
      } finally {
        await s.close(tester);
      }
    });

    for (final blur in [false, true]) {
      final end = blur ? 'leaving the app' : 'pointer cancellation';
      testWidgets('first report closes on $end, $motion', (tester) async {
        final s = await _dawn(tester, still);
        try {
          final finger = await tester.startGesture(tester.getCenter(_note));
          await tester.pump(HoldToReveal.holdDelay);
          await tester.pump(fingerFrame);
          expect(_report, findsOneWidget);
          if (blur) {
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
            await tester.pump();
            expect(_report, findsNothing);
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            );
          }
          await finger.cancel();
          await s.settle(tester);
          expect(_report, findsNothing);
          expect(_card, findsNothing);
          expect(s.posts('/night-results/seen/'), 1);
          expect(s.posts('/ready/'), 0);
        } finally {
          if (blur) {
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            );
          }
          await s.close(tester);
        }
      });
    }

    testWidgets('a first tap only tucks the dawn card, $motion', (
      tester,
    ) async {
      final s = await _dawn(tester, still);
      await pressLikeAFinger(
        tester,
        _note,
        beforeLift: () => expect(_report, findsNothing),
      );
      await s.settle(tester);
      expect(_card, findsNothing);
      expect(_report, findsNothing);
      expect(s.posts('/night-results/seen/'), 1);
      await s.close(tester);
    });

    testWidgets('a short hold does not leave a private report up, $motion', (
      tester,
    ) async {
      final s = await _dawn(tester, still);
      final finger = await tester.startGesture(tester.getCenter(_note));
      await tester.pump(HoldToReveal.holdDelay);
      await tester.pump(fingerFrame);
      expect(_report, findsOneWidget);
      await finger.up(timeStamp: HoldToReveal.holdDelay + fingerFrame);
      await tester.pump();
      expect(_report, findsNothing);
      await s.settle(tester);
      expect(_report, findsNothing);
      expect(s.posts('/night-results/seen/'), 1);
      await s.close(tester);
    });
  }

  testWidgets('a second finger cannot take a card from the first', (
    tester,
  ) async {
    final s = await _dawn(tester, false);
    final card = await tester.startGesture(tester.getCenter(_card));
    final note = await tester.startGesture(tester.getCenter(_note));
    await tester.pump(HoldToReveal.holdDelay);
    await s.settle(tester);
    expect(_card, findsOneWidget);
    expect(_report, findsNothing);
    await note.up();
    await s.settle(tester);
    expect(_card, findsOneWidget);
    expect(s.posts('/night-results/seen/'), 0);
    await card.up();
    await s.settle(tester);
    expect(_card, findsNothing);
    expect(_report, findsNothing);
    expect(s.posts('/night-results/seen/'), 1);
    await s.close(tester);
  });
}
