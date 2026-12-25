// The player the whole table waits for, whose tap is lost again and again
// (the playtester: 08 said "4 of 4 ready" with the check, 09 "4 of 4 voted",
// while the server had 3): the count and the own hourglass stay what the
// server has, and "Try again" stays put however often it goes by itself.

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/sheet/sheet_data.dart' show pendingOnly;
import '../../../helpers/shell_setup.dart';

final _button = find.byType(PrimaryButton).last;

void main() {
  for (final (name, me, path, answer, ownTag) in const [
    (
      '08',
      'me_discussion_choose_seer',
      '/ready/',
      'game/ready_talk',
      [TagState.pending],
    ),
    // 09 lists the others alone: the count is the one sign of the own vote.
    ('09', 'me_voting_picked', '/vote/', 'game/vote_locked', <TagState>[]),
  ]) {
    testWidgets('$name, the last one waited for: lost and sent again five '
        'times over, never "5 of 5", never a flicker', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        pendingOnly(recordedMe(me), {'Ana'}),
        learned: Cue.values.toSet(),
        before: (s) => s.answerNightResultsSeen(),
      );
      await s.settle(tester);
      s.failPost(path);
      await pressLikeAFinger(tester, _button);
      await s.settle(tester);

      void lostAndStill(String when) {
        final press = tester.widget<PressLayer>(
          find.descendant(of: _button, matching: find.byType(PressLayer)),
        );
        expect(press.press.value, closeTo(0, 0.001), reason: 'up, $when');
        expect(
          find.descendant(
            of: _button,
            matching: find.text(BannerCopy.tryAgain),
          ),
          findsOneWidget,
          reason: when,
        );
        expect(find.textContaining('5 of 5'), findsNothing, reason: when);
        expect(
          [
            for (final tag in tester.widgetList<NameTag>(find.byType(NameTag)))
              if (tag.name == 'Ana') tag.state,
          ],
          ownTag,
          reason: when,
        );
      }

      lostAndStill('lost');
      final post = '/onuw/games/${s.gameId}$path';
      for (var round = 1; round <= 5; round++) {
        final sent = s.posts(path);
        final answers = s.http.hold(method: 'POST', path: post);
        for (var i = 0; i < 60; i++) {
          await tester.pump(fingerFrame);
          lostAndStill('on its way by itself, round $round');
        }
        expect(s.posts(path), greaterThan(sent), reason: 'it was sent again');
        answers.releaseAll();
        s.http.stopHolding(method: 'POST', path: post);
        for (var i = 0; i < 10; i++) {
          await tester.pump(fingerFrame);
          lostAndStill('lost again, round $round');
        }
      }

      s.answerPost(path, answer);
      await tester.pump(testHealTiming.maxRetry * 2);
      await s.settle(tester);
      expect(find.text(BannerCopy.tryAgain), findsNothing);
      expect(
        tester.widget<PrimaryButton>(_button).phase,
        isIn([ButtonPhase.done, ButtonPhase.on]),
      );
      await s.close(tester);
    });
  }
}
