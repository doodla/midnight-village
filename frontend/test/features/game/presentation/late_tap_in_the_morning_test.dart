import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/shell_setup.dart';

// "Chosen" gives its place to "Ready to vote" as the morning comes, the
// night's card open over the talk: a finger already on its way to "Chosen"
// presses nothing and leaves the card (`FootGuard`, `NightCardOver`).

const _ms = Duration(milliseconds: 1);

Finder get _card => find.byType(HeldFace);
Finder get _ready => find.descendant(
  of: find.byType(TalkScreen),
  matching: find.byType(PrimaryButton),
);

/// The Seer has chosen, her card is open, and [read] later the night ends:
/// the talk's first frame, and where "Chosen" was.
Future<(ShellSetup, Offset)> _morning(
  WidgetTester tester, {
  required Duration read,
  required bool still,
}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_seer'),
    learned: Cue.values.toSet(),
    disableAnimations: still,
  );
  await s.settle(tester);
  s
    ..answerPost('/action/', 'game/choose_submitted_seer')
    ..answerPost('/night-results/seen/', 'game/night_results_seen')
    ..answerPost('/ready/', 'game/ready_talk');
  await pressLikeAFinger(tester, find.text('Cleo').last);
  await tester.pump();
  final choose = tester.getCenter(find.byType(PrimaryButton).last);
  await pressAtLikeAFinger(tester, choose);
  for (var i = 0; i < 40 && _card.evaluate().isEmpty; i++) {
    await tester.pump(_ms * 10);
  }
  expect(_card, findsOneWidget);
  await tester.pump(read);
  s
    ..answerMe(recordedMe('me_discussion_choose_seer'))
    ..resume();
  for (var i = 0; i < 60 && find.byType(TalkScreen).evaluate().isEmpty; i++) {
    await tester.pump(_ms * 5);
  }
  expect(find.byType(TalkScreen), findsOneWidget);
  return (s, choose);
}

void main() {
  for (final still in [false, true]) {
    for (final read in [_ms * 700, _ms * 5000]) {
      final how =
          ', ${read.inMilliseconds} ms after the card opened'
          '${still ? ', reduce motion' : ''}';

      for (final after in [0, 100, 300, 480]) {
        testWidgets('a tap on "Chosen" $after ms too late is nobody\'s$how', (
          tester,
        ) async {
          final (s, spot) = await _morning(tester, read: read, still: still);
          await tester.pump(_ms * after);
          await pressAtLikeAFinger(tester, spot);
          await tester.pump(_ms * 100);
          expect(s.posts('/ready/'), 0);
          expect(tester.widget<PrimaryButton>(_ready).phase, ButtonPhase.ready);
          expect(_card, findsOneWidget, reason: 'still to be read');
          await s.close(tester);
        });
      }

      testWidgets('half a second on, the spot is Ready to vote$how', (
        tester,
      ) async {
        final (s, spot) = await _morning(tester, read: read, still: still);
        await tester.pump(_ms * 500);
        await pressAtLikeAFinger(tester, spot);
        await tester.pump(_ms * 100);
        expect(s.posts('/ready/'), 1);
        expect(find.byType(NightBoard), findsNothing);
        expect(_card, findsOneWidget, reason: 'Ready does not put it away');
        await s.close(tester);
      });
    }
  }
}
