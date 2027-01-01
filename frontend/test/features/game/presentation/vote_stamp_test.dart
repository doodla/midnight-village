import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/paper_seal.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/sent_screens.dart';
import '../../../helpers/shell_setup.dart';

// 09, a vote landing: the seal is pressed on the slip at the tap; the row turns
// red on the first frame with a confirmed vote. The board has one seal.

/// The names whose slip has the seal, and those with any red on them.
List<String> _with(WidgetTester tester, bool Function(Element slip) has) => [
  for (final slip in find.byType(VoteSlip).evaluate())
    if (has(slip)) (slip.widget as VoteSlip).name,
];

bool _any(Element slip, bool Function(Widget) test) => find
    .descendant(
      of: find.byElementPredicate((e) => e == slip),
      matching: find.byWidgetPredicate(test),
    )
    .evaluate()
    .isNotEmpty;

List<String> _sealed(WidgetTester tester) =>
    _with(tester, (slip) => _any(slip, (w) => w is PaperSeal));

List<String> _red(WidgetTester tester) => _with(tester, (slip) {
  final danger = slip.ground.danger;
  return _any(slip, (w) => w is PaperPiece && w.fill == danger);
});

/// The names a screen reader hears "your vote" on, and as chosen.
List<String> _heard(WidgetTester tester) => _with(
  tester,
  (slip) => _any(
    slip,
    (w) =>
        w is Semantics &&
        (w.properties.value ?? '').contains(SpokenCopy.yourVote) &&
        w.properties.selected == true,
  ),
);

bool _down(WidgetTester tester) => tester
    .widgetList<PaperSeal>(find.byType(PaperSeal))
    .every((seal) => seal.landing!.value == 1);

void main() {
  final screen = sentScreens[3];

  Future<ShellSetup> open(WidgetTester tester, {bool still = false}) =>
      openSent(tester, screen, still: still);

  Future<ShellSetup> given(WidgetTester tester) async {
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_voting_locked'),
      learned: Cue.values.toSet(),
    );
    await s.settle(tester);
    return s;
  }

  for (final still in [false, true]) {
    testWidgets('a slow line${still ? ', reduce motion' : ''}: the seal alone '
        'is down until the answer, then the red', (tester) async {
      final s = await open(tester, still: still);
      final answers = holdAnswers(s, screen);
      s.answerPost('/vote/', 'game/vote_locked');
      await pressLikeAFinger(tester, sentButton.last);
      await tester.pump();
      if (!still) await tester.pump(Motion.press);
      expect(_sealed(tester), ['Cleo']);
      expect(_down(tester), isTrue);
      for (var i = 0; i < 40; i++) {
        await tester.pump(fingerFrame);
        expect(_sealed(tester), ['Cleo'], reason: 'frame $i');
        expect(_red(tester), isEmpty, reason: 'frame $i');
      }
      answers.releaseAll();
      await s.settle(tester);
      expect(_sealed(tester), ['Cleo']);
      expect(_red(tester), ['Cleo']);
      await s.close(tester);
    });
  }

  testWidgets('a quick answer colors the whole slip while the seal lands', (
    tester,
  ) async {
    final s = await open(tester);
    s.answerPost('/vote/', 'game/vote_locked');
    await pressLikeAFinger(tester, sentButton.last);
    var confirmed = false;
    for (var i = 0; i < 40; i++) {
      final heard = _heard(tester);
      expect(
        _red(tester),
        heard,
        reason: 'visible and spoken vote on frame $i',
      );
      if (!confirmed && heard.isNotEmpty) {
        expect(_down(tester), isFalse, reason: 'confirmation must not wait');
        confirmed = true;
      }
      if (confirmed) {
        expect(_sealed(tester), ['Cleo']);
        expect(_red(tester), ['Cleo']);
      }
      await tester.pump(fingerFrame);
    }
    expect(confirmed, isTrue);
    await s.settle(tester);
    await s.close(tester);
  });

  testWidgets('lost: never red, the seal lifts off and the button speaks; '
      '"Try again" presses it down again', (tester) async {
    final s = await open(tester);
    s.failPost('/vote/');
    await pressLikeAFinger(tester, sentButton.last);
    for (var i = 0; i < 40; i++) {
      await tester.pump(fingerFrame);
      expect(_red(tester), isEmpty, reason: 'frame $i');
    }
    await s.settle(tester);
    expect(_sealed(tester), isEmpty);
    expectLost(tester, screen);
    final answers = holdAnswers(s, screen);
    await tester.pump(testHealTiming.maxRetry);
    s.answerPost('/vote/', 'game/vote_locked');
    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    await tester.pump(Motion.press);
    await tester.pump(Motion.press);
    expect(_sealed(tester), ['Cleo']);
    expect(_red(tester), isEmpty);
    answers.releaseAll();
    stopHolding(s, screen);
    await s.settle(tester);
    expect(_red(tester), ['Cleo']);
    await s.close(tester);
  });

  testWidgets('a change of vote: the one seal goes to the new name at the tap, '
      'and the red leaves the old one with it; lost, both are back', (
    tester,
  ) async {
    final s = await given(tester);
    final answers = holdAnswers(s, screen);
    s.failPost('/vote/');
    await pressLikeAFinger(tester, voteRow('Ben'));
    await tester.pump(Motion.settle);
    await pressLikeAFinger(tester, sentButton.last);
    for (var i = 0; i < 20; i++) {
      await tester.pump(fingerFrame);
    }
    expect(_sealed(tester), ['Ben']);
    expect(_red(tester), isEmpty, reason: 'two marks read as two votes');
    expect(_heard(tester), isEmpty, reason: 'heard as it is seen');
    answers.releaseAll();
    stopHolding(s, screen);
    await s.settle(tester);
    expect(buttonSays(BannerCopy.tryAgain), isTrue);
    expect(_sealed(tester), ['Cleo']);
    expect(_red(tester), ['Cleo']);
    expect(_heard(tester), ['Cleo']);
    await s.close(tester);
  });

  testWidgets('the last voter: the end comes while the seal is still landing, '
      'the red holds nothing back', (tester) async {
    final results = recordedResults('results');
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_voting_picked'),
      learned: Cue.values.toSet(),
      before: (s) => s.answerResults(results),
    );
    await s.settle(tester);
    s.answerPost('/vote/', 'game/vote_locked');
    await pressLikeAFinger(tester, sentButton.last);
    s
      ..answerMe(resultsMeFor(results, viewer: 'Ana', host: 'Ana'))
      ..resume();
    var frames = 0;
    while (find.byType(EndBoardView).evaluate().isEmpty && frames < 60) {
      await tester.pump(fingerFrame);
      frames++;
    }
    expect(frames, lessThan(5));
    expect(_down(tester), isFalse, reason: 'the seal had not landed yet');
    await s.close(tester);
  });

  testWidgets('"No one" is stamped as a name is: the seal, then the red', (
    tester,
  ) async {
    final s = await open(tester);
    void answerWith(String answer) => s.http.answer(
      'POST',
      '/onuw/games/${s.gameId}/vote/',
      withValues(ContractSamples.map('http/game/$answer'), {
        'target_player_id': null,
      }),
    );
    answerWith('vote_repicked');
    await pressLikeAFinger(tester, voteRow(VoteCopy.noOne));
    await s.settle(tester);
    final answers = holdAnswers(s, screen);
    answerWith('vote_locked');
    await pressLikeAFinger(tester, sentButton.last);
    await tester.pump(Motion.press);
    await tester.pump(Motion.press);
    expect(_sealed(tester), [VoteCopy.noOne]);
    expect(_red(tester), isEmpty);
    answers.releaseAll();
    await s.settle(tester);
    expect(_red(tester), [VoteCopy.noOne]);
    await s.close(tester);
  });
}
