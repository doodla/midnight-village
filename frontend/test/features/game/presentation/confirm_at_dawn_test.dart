import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/shell_setup.dart';

// The night ends by its clock as a player goes to confirm their pick: the
// press is the night's or nobody's, never "Ready to vote" (`FootGuard`).

const _ms = Duration(milliseconds: 1);

/// The Troublemaker's two cards picked and not confirmed: the board, and
/// where its confirm is.
Future<(ShellSetup, Offset)> _picked(
  WidgetTester tester, {
  required bool still,
}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_troublemaker'),
    learned: Cue.values.toSet(),
    disableAnimations: still,
  );
  await s.settle(tester);
  s
    ..answerPost('/action/', 'game/choose_submitted_troublemaker')
    ..answerPost('/ready/', 'game/ready_talk');
  for (final name in ['Cleo', 'Esme']) {
    await pressLikeAFinger(tester, find.text(name).last);
    await tester.pump();
  }
  final confirm = find.byType(PrimaryButton).last;
  expect(tester.widget<PrimaryButton>(confirm).phase, ButtonPhase.ready);
  return (s, tester.getCenter(confirm));
}

/// The night's clock runs out: pumps to the talk's first frame.
Future<void> _nightEnds(WidgetTester tester, ShellSetup s) async {
  s
    ..answerMe(recordedMe('me_discussion_choose_troublemaker'))
    ..resume();
  for (var i = 0; i < 60 && find.byType(TalkScreen).evaluate().isEmpty; i++) {
    await tester.pump(_ms * 5);
  }
  expect(find.byType(TalkScreen), findsOneWidget);
  // The first frame that shows any of it.
  await tester.pump(fingerFrame);
}

void main() {
  for (final still in [false, true]) {
    final how = still ? ', reduce motion' : '';

    testWidgets('confirm pressed 100 ms before the night ends is the '
        'night\'s$how', (tester) async {
      final (s, confirm) = await _picked(tester, still: still);
      await pressAtLikeAFinger(tester, confirm);
      s
        ..answerMe(recordedMe('me_discussion_choose_troublemaker'))
        ..resume();
      await tester.pump(_ms * 700);
      expect(s.posts('/action/'), 1);
      // What it did is up: a double tap there puts it away, and no more.
      expect(find.byType(TalkScreen), findsNothing);
      await pressAtLikeAFinger(tester, confirm);
      await tester.pump(_ms * 20);
      expect(find.byType(TalkScreen), findsOneWidget);
      await pressAtLikeAFinger(tester, confirm);
      await tester.pump(_ms * 100);
      expect(s.posts('/ready/'), 0);
      await s.close(tester);
    });

    testWidgets('the touch that puts the night\'s result away brings the talk: '
        'its button answers the next press$how', (tester) async {
      final (s, confirm) = await _picked(tester, still: still);
      await pressAtLikeAFinger(tester, confirm);
      s
        ..answerMe(recordedMe('me_discussion_choose_troublemaker'))
        ..resume();
      await tester.pump(_ms * 700);
      await pressAtLikeAFinger(tester, confirm);
      await tester.pump(fingerFrame);
      await tester.pump(fingerFrame);
      await tester.pump(_ms * 320);
      expect(find.byType(TalkScreen), findsOneWidget);
      await pressAtLikeAFinger(tester, confirm);
      await tester.pump(_ms * 100);
      expect(s.posts('/ready/'), 1);
      await s.close(tester);
    });

    for (final late in [0, 1, 16]) {
      testWidgets('so it does with a new view landing $late ms after that '
          'touch$how', (tester) async {
        final (s, confirm) = await _picked(tester, still: still);
        await pressAtLikeAFinger(tester, confirm);
        s
          ..answerMe(recordedMe('me_discussion_choose_troublemaker'))
          ..resume();
        await tester.pump(_ms * 700);
        final finger = await tester.startGesture(confirm);
        for (var i = 0; i < fingerFrames; i++) {
          await tester.pump(fingerFrame);
        }
        expect(find.byType(TalkScreen), findsNothing);
        await finger.up();
        if (late > 0) await tester.pump(_ms * late);
        s.ws.addServerEvent(
          GameEvents.ownView(recordedMe('me_discussion_choose_troublemaker')),
        );
        await tester.pump();
        await tester.pump(fingerFrame);
        await tester.pump(fingerFrame);
        await tester.pump(_ms * 320);
        expect(find.byType(TalkScreen), findsOneWidget);
        await pressAtLikeAFinger(tester, confirm);
        await tester.pump(_ms * 100);
        expect(s.posts('/ready/'), 1);
        await s.close(tester);
      });
    }

    testWidgets('a finger on confirm as the night ends does not press the '
        'talk\'s button$how', (tester) async {
      final (s, confirm) = await _picked(tester, still: still);
      final finger = await tester.startGesture(confirm);
      await tester.pump(fingerFrame);
      await _nightEnds(tester, s);
      await finger.up();
      await tester.pump(_ms * 100);
      expect(s.posts('/ready/'), 0);
      await s.close(tester);
    });

    for (final after in [0, 300, 480]) {
      testWidgets('confirm pressed $after ms after the night ended is '
          'nobody\'s$how', (tester) async {
        final (s, confirm) = await _picked(tester, still: still);
        await _nightEnds(tester, s);
        await tester.pump(_ms * after);
        await pressAtLikeAFinger(tester, confirm);
        await tester.pump(_ms * 100);
        expect(s.posts('/action/'), 0);
        expect(s.posts('/ready/'), 0);
        final ready = find.descendant(
          of: find.byType(TalkScreen),
          matching: find.byType(PrimaryButton),
        );
        expect(tester.widget<PrimaryButton>(ready).phase, ButtonPhase.ready);
        await s.close(tester);
      });
    }

    testWidgets('half a second on, the same spot is Ready to vote$how', (
      tester,
    ) async {
      final (s, confirm) = await _picked(tester, still: still);
      await _nightEnds(tester, s);
      await tester.pump(_ms * 500);
      await pressAtLikeAFinger(tester, confirm);
      await tester.pump(_ms * 100);
      expect(s.posts('/ready/'), 1);
      expect(find.byType(NightBoard), findsNothing);
      await s.close(tester);
    });
  }
}
