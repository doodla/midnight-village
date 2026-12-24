import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';

import '../../../helpers/component_sheet.dart' show holdAndLetGo;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/shell_setup.dart';

ButtonPhase _phase(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.byType(PrimaryButton).last).phase;

const _role = 'Seer';

/// A hold of exactly [HoldToReveal.holdDelay], the shortest that shows the
/// face: the face is up while the finger stays, and down once it lifts.
Future<void> _holdShowsTheRole(WidgetTester tester, String why) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byType(FaceDownCard)),
  );
  await tester.pump(HoldToReveal.holdDelay);
  await tester.pump(HoldToReveal.flip);
  expect(find.byType(HeldFace), findsOneWidget, reason: why);
  expect(find.text(_role), findsWidgets, reason: why);
  await gesture.up();
  await tester.pump();
  await tester.pump(HoldToReveal.flip);
  await tester.pump(HoldToReveal.flip);
  expect(find.byType(HeldFace), findsNothing, reason: '$why: let go');
  expect(_phase(tester), ButtonPhase.done, reason: '$why: still Ready');
}

void main() {
  group('04 after Ready: holding the card still shows the role', () {
    testWidgets('after the Ready answer lands, and after another player '
        'readies', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_look_stage'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.answerPost('/ready/', 'game/ready_look');
      await holdAndLetGo(tester, find.byType(FaceDownCard));
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      await _holdShowsTheRole(tester, 'on the tap, before the answer');

      await s.settle(tester);
      expect(s.posts('/ready/'), 1);
      await _holdShowsTheRole(tester, 'the answer landed');

      s.answerMe(recordedMe('me_look_ready'));
      s.ws.addServerEvent(ContractSamples.map('ws/game/progress_look'));
      await s.settle(tester);
      await _holdShowsTheRole(tester, 'the count changed');
      await _holdShowsTheRole(tester, 'every time');
      await s.close(tester);
    });

    testWidgets('a restart into the look stage already ready', (tester) async {
      final s = await ShellSetup.pump(tester, recordedMe('me_look_ready'));
      await s.settle(tester);
      expect(_phase(tester), ButtonPhase.done);
      await _holdShowsTheRole(tester, 'restarted ready');
      await s.close(tester);
    });

    testWidgets('a screen reader activating the card after Ready reads the '
        'role', (tester) async {
      final semantics = tester.ensureSemantics();
      final s = await ShellSetup.pump(tester, recordedMe('me_look_ready'));
      await s.settle(tester);
      final hidden = SpokenCopy.hidden.fill({'target': CardCopy.headline});
      tester.semantics.tap(
        find.semantics.byPredicate(
          (node) => node.label.startsWith(hidden),
          describeMatch: (_) => hidden,
        ),
      );
      await tester.pump();
      await tester.pump(HoldToReveal.flip);
      expect(find.byType(HeldFace), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(_role)), findsWidgets);
      expect(_phase(tester), ButtonPhase.done);
      await s.close(tester);
      semantics.dispose();
    });
  });

  for (final madeAhead in [false, true]) {
    group('04 as the night comes, the finger still down'
        '${madeAhead ? ', the board standing' : ''}', () {
      /// The night, until well after it has fallen; [frame] each frame, with
      /// how long the card has been going.
      Future<void> night(
        WidgetTester tester,
        ShellSetup s,
        TestGesture finger,
        void Function(Duration going) frame,
      ) async {
        s
          ..answerMe(recordedMe('me_choose_prompt_seer'))
          ..resume();
        const tick = Duration(milliseconds: 16);
        Duration? going;
        for (var i = 0; i < 200; i++) {
          await tester.pump(tick);
          final cards = find.byType(YourCardScreen);
          final board = find.byType(NightScreen);
          if (going == null && tester.any(board)) going = Duration.zero;
          if (going == null) continue;
          frame(going);
          if (i == 199) expect(cards, findsNothing);
          going += tick;
        }
        expect(going, isNotNull, reason: 'the night fell');
        await finger.up();
        for (var i = 0; i < 20; i++) {
          await tester.pump(tick);
          frame(going!);
        }
        expect(tester.takeException(), isNull);
      }

      Future<(ShellSetup, TestGesture)> held(
        WidgetTester tester,
        Duration time,
      ) async {
        final s = await ShellSetup.pump(
          tester,
          recordedMe('me_look_ready'),
          learned: Cue.values.toSet(),
          madeAhead: madeAhead,
        );
        await s.settle(tester);
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(FaceDownCard)),
        );
        await tester.pump(time);
        return (s, finger);
      }

      testWidgets('the player\'s own card turns back where it is, and stays '
          'down', (tester) async {
        final (s, finger) = await held(tester, HoldToReveal.holdDelay);
        await tester.pump(HoldToReveal.flip);
        expect(find.byType(HeldFace), findsOneWidget);
        await night(tester, s, finger, (going) {
          if (going > HoldToReveal.flip * 2) {
            expect(find.byType(HeldFace), findsNothing, reason: '$going');
          }
        });
        await s.close(tester);
      });

      testWidgets('a hold begun and not yet a hold shows nothing', (
        tester,
      ) async {
        final (s, finger) = await held(
          tester,
          HoldToReveal.holdDelay - const Duration(milliseconds: 40),
        );
        await night(
          tester,
          s,
          finger,
          (going) =>
              expect(find.byType(HeldFace), findsNothing, reason: '$going'),
        );
        await s.close(tester);
      });
    });
  }
}
