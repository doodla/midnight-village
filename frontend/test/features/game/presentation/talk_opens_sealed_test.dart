// The talk opens with My night sealed, for every role (owner, 29 November
// 2026: "Hide it until I hold"): from the dawn's first frame to rest, nobody
// beside the phone can read its night from it. Held, it shows; let go, it
// hides; the first hold is the ack. A night not yet seen stirs the seal.

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_story_view.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/shell_setup.dart';

/// Every recorded `/me/` of the talk as a night ends: one per role and
/// night the server records.
final _talks = [
  for (final s in ContractSamples.index)
    if (s.isHttp &&
        s.status == 200 &&
        s.name.startsWith('http/game/me_discussion_'))
      s.name.substring('http/game/'.length),
];

void _answerAck(ShellSetup s) =>
    s.answerPost('/night-results/seen/', 'game/night_results_seen');

void _expectSealed(String why) {
  expect(find.byType(NightStoryView), findsNothing, reason: why);
  expect(find.byType(MyNightPanel), findsNothing, reason: why);
}

/// Every frame from now until [length] has gone by: sealed.
Future<void> _sealedThrough(WidgetTester tester, Duration length) async {
  const frame = Duration(milliseconds: 16);
  for (var t = Duration.zero; t < length; t += frame) {
    await tester.pump(frame);
    if (find.byType(TalkView).evaluate().isNotEmpty) _expectSealed('at $t');
  }
}

void main() {
  test('every role has a recorded talk', () {
    expect(_talks.length, greaterThan(20));
  });

  for (final name in _talks) {
    testWidgets('$name: sealed from the first frame and at rest; held it '
        'shows and acknowledges; let go it hides', (tester) async {
      final me = recordedMe(name);
      final parsed = GameMe.fromJson(me);
      final s = await ShellSetup.pump(
        tester,
        me,
        learned: Cue.values.toSet(),
        before: _answerAck,
      );
      _expectSealed('the first frame');
      await _sealedThrough(tester, SealedNote.stirTime + Motion.scene);
      await s.settle(tester);
      _expectSealed('at rest');
      expect(find.byType(SealedNote), findsOneWidget);
      expect(s.posts('/night-results/seen/'), 0, reason: 'nothing seen yet');
      expect(
        tester.widget<SealedNote>(find.byType(SealedNote)).stir > 0,
        parsed.hasUnseenResults,
        reason: 'the seal stirs where the night is not yet seen',
      );

      final finger = await holdDown(tester, find.byType(SealedNote));
      expect(find.byType(NightStoryView), findsOneWidget, reason: 'held');
      await finger.up();
      await tester.pump();
      _expectSealed('let go');
      await s.settle(tester);
      expect(s.posts('/night-results/seen/'), 1, reason: 'the first hold');
      await s.close(tester);
    });
  }

  for (final (night, talk) in [
    ('me_choose_chosen', 'me_discussion_choose_seer'),
    ('me_choose_prompt_villager', 'me_discussion_choose_villager'),
  ]) {
    testWidgets('$talk: the dawn from the night board, every frame sealed', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe(night),
        learned: Cue.values.toSet(),
        before: _answerAck,
      );
      await s.settle(tester);
      s.answerMe(recordedMe(talk));
      s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
      await _sealedThrough(tester, Motion.scene * 2 + SealedNote.stirTime);
      await s.settle(tester);
      expect(find.byType(TalkScreen), findsOneWidget);
      _expectSealed('at rest');
      expect(s.posts('/night-results/seen/'), 0);
      await s.close(tester);
    });
  }
}
