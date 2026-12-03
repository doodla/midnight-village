import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../../helpers/component_sheet.dart' show holdAndLetGo;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/shell_setup.dart';

String _button(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.byType(PrimaryButton).last).label;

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
  expect(_button(tester), CommonCopy.readyDone, reason: '$why: still Ready');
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
      expect(_button(tester), CommonCopy.readyDone);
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
      expect(_button(tester), CommonCopy.readyDone);
      await s.close(tester);
      semantics.dispose();
    });
  });
}
