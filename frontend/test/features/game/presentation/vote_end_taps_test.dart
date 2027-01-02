import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_reveal.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/shell_setup.dart';

// The vote and the night end by themselves, whoever acted last: a finger on
// its way to the last screen's button presses nothing on the next one, and
// takes nothing from it (`FootGuard`). The host's thumb once sent the whole
// table back to the lobby before the reveal.

const _ms = Duration(milliseconds: 1);

void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(411, 823)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Ana, the host, at the vote with a name picked, and her button's middle.
Future<(ShellSetup, Offset)> _voting(WidgetTester tester) async {
  _phone(tester);
  final results = recordedResults('results');
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_voting_picked'),
    learned: Cue.values.toSet(),
    before: (s) => s.answerResults(results),
  );
  await s.settle(tester);
  s.answerPost('/vote/', 'game/vote_locked');
  return (s, tester.getCenter(find.byType(PrimaryButton).last));
}

/// The last vote is in: pumps to the end board's reveal.
Future<void> _voteEnds(WidgetTester tester, ShellSetup s) async {
  final results = recordedResults('results');
  s
    ..answerMe(resultsMeFor(results, viewer: 'Ana', host: 'Ana'))
    ..resume();
  for (var i = 0; i < 200 && !_revealing(tester); i++) {
    await tester.pump(_ms * 5);
  }
  expect(_revealing(tester), isTrue);
}

bool _revealing(WidgetTester tester) => tester
    .widgetList<EndRevealScope>(find.byType(EndRevealScope))
    .any((scope) => scope.driver != null);

int _playedAgain(ShellSetup s) =>
    s.http.requests.where((r) => r.path.endsWith('/play-again/')).length;

void main() {
  for (final since in [null, 50, 1500]) {
    testWidgets(
      'the vote ends ${since == null ? 'on its clock' : '$since ms '
                'after the host\'s own vote'}: their finger is not Play again '
      'and the reveal plays on',
      (tester) async {
        final (s, vote) = await _voting(tester);
        if (since != null) {
          await pressAtLikeAFinger(tester, vote);
          await tester.pump(_ms * since);
        }
        await _voteEnds(tester, s);
        final again = tester.getRect(
          find.descendant(
            of: find.byType(EndBoardView),
            matching: find.byType(PrimaryButton),
          ),
        );
        await tester.pump(_ms * 100);
        await pressAtLikeAFinger(tester, again.center);
        await tester.pump(_ms * 20);
        expect(_playedAgain(s), 0);
        expect(
          _revealing(tester),
          isTrue,
          reason: 'let go, it settles nothing',
        );
        await s.close(tester);
      },
    );
  }

  testWidgets('the host\'s Vote taps run on past the vote\'s end: no new '
      'game for 1.5 s', (tester) async {
    final (s, vote) = await _voting(tester);
    await pressAtLikeAFinger(tester, vote);
    await _voteEnds(tester, s);
    final again = tester.getRect(
      find.descendant(
        of: find.byType(EndBoardView),
        matching: find.byType(PrimaryButton),
      ),
    );
    expect(again.contains(vote), isTrue, reason: 'the same spot');
    // Five taps a second.
    for (var at = 0; at < Motion.tapsRunOn.inMilliseconds - 200; at += 200) {
      await pressAtLikeAFinger(tester, vote);
      await tester.pump(_ms * 104);
      expect(_playedAgain(s), 0, reason: '$at ms');
    }
    expect(_revealing(tester), isTrue, reason: 'let go, they settle nothing');
    await s.close(tester);
  });

  testWidgets('two fingers drumming past the vote\'s end: no new game for '
      '1.5 s', (tester) async {
    final (s, _) = await _voting(tester);
    await _voteEnds(tester, s);
    final again = tester.getRect(
      find.descendant(
        of: find.byType(EndBoardView),
        matching: find.byType(PrimaryButton),
      ),
    );
    for (var at = 0; at < Motion.tapsRunOn.inMilliseconds - 200; at += 120) {
      final side = at % 240 == 0 ? -45.0 : 45.0;
      await pressAtLikeAFinger(tester, again.center + Offset(side, 0));
      await tester.pump(_ms * 24);
      expect(_playedAgain(s), 0, reason: '$at ms');
    }
    expect(_revealing(tester), isTrue, reason: 'let go, they settle nothing');
    await s.close(tester);
  });

  testWidgets('half a second on, a touch there settles the reveal', (
    tester,
  ) async {
    final (s, _) = await _voting(tester);
    await _voteEnds(tester, s);
    // The first picture that shows any of it.
    await tester.pump(fingerFrame);
    await tester.pump(_ms * 520);
    expect(_revealing(tester), isTrue);
    s.http.answer(
      'POST',
      '/lobbies/${s.me['lobby_code']}/play-again/',
      null,
      status: 503,
    );
    await pressLikeAFinger(
      tester,
      find.descendant(
        of: find.byType(EndBoardView),
        matching: find.byType(PrimaryButton),
      ),
    );
    await tester.pump(_ms * 20);
    expect(_revealing(tester), isFalse);
    expect(_playedAgain(s), greaterThan(0));
    await s.close(tester);
  });

  testWidgets('a night over straight from the card, just after Ready: the '
      'next press is not Ready to vote', (tester) async {
    _phone(tester);
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_look_stage'),
      learned: Cue.values.toSet(),
    );
    await s.settle(tester);
    final look = await tester.startGesture(
      tester.getCenter(find.byType(FaceDownCard).first),
    );
    await tester.pump(_ms * 200);
    await s.settle(tester);
    await look.up();
    await s.settle(tester);
    s.answerPost('/ready/', 'game/ready_talk');
    await pressLikeAFinger(
      tester,
      find.widgetWithText(PrimaryButton, CardCopy.ready),
    );
    final ready = s.posts('/ready/');
    expect(ready, 1);
    await tester.pump(_ms * 400);
    s
      ..answerMe(recordedMe('me_discussion_choose_villager'))
      ..resume();
    for (var i = 0; i < 60 && find.byType(TalkScreen).evaluate().isEmpty; i++) {
      await tester.pump(_ms * 5);
    }
    await pressLikeAFinger(
      tester,
      find.descendant(
        of: find.byType(TalkScreen),
        matching: find.byType(PrimaryButton),
      ),
    );
    await tester.pump(_ms * 100);
    expect(s.posts('/ready/'), ready);
    await s.close(tester);
  });
}
