import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/mock_http_client.dart' show HeldReplies;
import '../../../helpers/shell_setup.dart';

/// A choose that closes the window: the server moves the table to the talk
/// as it takes the choose, so the dawn can come before the choose's answer
/// or just after it. The result still opens on the board by itself and
/// stays until the player's touch (owner, 4 December 2026: "Delaying
/// information is not a good thing").

Finder get _held => find.byType(HeldFace);

/// A role's board, talk and choose answer. No answer is recorded for the
/// Drunk, a lone Werewolf or the Doppelganger's follow-up ([answer] null):
/// theirs stays out, behind a stand-in that is never served.
typedef _Role = ({
  String name,
  String night,
  String talk,
  String? answer,
  List<String> picks,
});

const _standIn = 'game/choose_submitted_villager';

const _roles = <_Role>[
  (
    name: 'the Seer',
    night: 'me_choose_prompt_seer',
    talk: 'me_discussion_choose_seer',
    answer: 'game/choose_submitted_seer',
    picks: ['Cleo'],
  ),
  (
    name: 'the Robber',
    night: 'me_choose_prompt_robber',
    talk: 'me_discussion_choose_robber',
    answer: 'game/choose_submitted_robber',
    picks: ['Ana'],
  ),
  (
    name: 'the Troublemaker',
    night: 'me_choose_prompt_troublemaker',
    talk: 'me_discussion_choose_troublemaker',
    answer: 'game/choose_submitted_troublemaker',
    picks: ['Ana', 'Ben'],
  ),
  (
    name: 'the Drunk',
    night: 'me_choose_prompt_drunk',
    talk: 'me_discussion_choose_drunk',
    answer: null,
    picks: ['Middle'],
  ),
  (
    name: 'a lone Werewolf',
    night: 'me_choose_prompt_werewolf_lone',
    talk: 'me_discussion_choose_werewolf_lone',
    answer: null,
    picks: ['Left'],
  ),
  (
    name: "the Doppelganger's Seer",
    night: 'me_choose_doppelganger_followup',
    talk: 'me_discussion_choose_doppelganger',
    answer: null,
    picks: ['Left', 'Middle'],
  ),
];

/// [role]'s board with its Choose pressed and the answer held.
Future<(ShellSetup, HeldReplies)> _pressed(
  WidgetTester tester,
  _Role role,
) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe(role.night),
    learned: Cue.values.toSet(),
  );
  await s.settle(tester);
  s.answerPost('/action/', role.answer ?? _standIn);
  s.answerPost('/night-results/seen/', 'game/night_results_seen');
  final held = s.http.hold(
    method: 'POST',
    path: '/onuw/games/${s.gameId}/action/',
  );
  for (final pick in role.picks) {
    await pressLikeAFinger(tester, find.text(pick).last);
    await tester.pump();
  }
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
  await tester.pump();
  return (s, held);
}

void _dawn(ShellSetup s, Map<String, dynamic> talk) {
  s.answerMe(talk);
  s.ws.addServerEvent(GameEvents.ownView(talk));
  s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
}

Future<void> _touchToTalk(WidgetTester tester, ShellSetup s) async {
  final finger = await tester.startGesture(const Offset(10, 300));
  await tester.pump(const Duration(milliseconds: 500));
  await s.settle(tester);
  expect(_held, findsNothing, reason: 'the touch puts the result away');
  expect(
    find.byType(NightBoard),
    findsOneWidget,
    reason: 'the dawn waits for the finger to lift',
  );
  await finger.up();
  await s.settle(tester);
  await tester.pump(const Duration(seconds: 3));
  await s.settle(tester);
  expect(_held, findsNothing);
  expect(find.byType(NightBoard), findsNothing);
  expect(find.byType(TalkScreen), findsOneWidget);
}

void main() {
  group('a result whose choose closes the window opens before the talk', () {
    for (final role in _roles) {
      testWidgets('${role.name}: the dawn before the answer', (tester) async {
        final (s, held) = await _pressed(tester, role);
        _dawn(s, recordedMe(role.talk));
        await s.settle(tester);
        if (role.answer != null) held.releaseAll();
        await s.settle(tester);
        expect(_held, findsOneWidget, reason: 'the result opens by itself');
        expect(find.byType(NightBoard), findsOneWidget);
        await tester.pump(const Duration(seconds: 3));
        await s.settle(tester);
        expect(_held, findsOneWidget, reason: 'it waits for a touch');
        await _touchToTalk(tester, s);
        await s.close(tester);
      });
    }

    for (final role in _roles.where((r) => r.answer != null)) {
      testWidgets('${role.name}: the answer just before the dawn', (
        tester,
      ) async {
        final (s, held) = await _pressed(tester, role);
        held.releaseAll();
        await tester.pump();
        await tester.pump();
        _dawn(s, recordedMe(role.talk));
        await s.settle(tester);
        expect(_held, findsOneWidget);
        expect(find.byType(NightBoard), findsOneWidget);
        await _touchToTalk(tester, s);
        await s.close(tester);
      });
    }

    testWidgets('a Villager keeps her card: nothing to read, the talk comes '
        'at once, before the answer', (tester) async {
      final (s, _) = await _pressed(tester, (
        name: 'a Villager',
        night: 'me_choose_prompt_villager',
        talk: 'me_discussion_choose_villager',
        answer: 'game/choose_submitted_villager',
        picks: ['You'],
      ));
      _dawn(s, recordedMe('me_discussion_choose_villager'));
      await s.settle(tester);
      await tester.pump(const Duration(seconds: 3));
      await s.settle(tester);
      expect(find.byType(NightBoard), findsNothing);
      expect(find.byType(TalkScreen), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('the Insomniac chooses nothing: her result is the talk\'s, '
        'sealed until she holds', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_insomniac'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.answerPost('/night-results/seen/', 'game/night_results_seen');
      _dawn(s, recordedMe('me_discussion_choose_insomniac'));
      await s.settle(tester);
      await tester.pump(const Duration(seconds: 3));
      await s.settle(tester);
      expect(find.byType(TalkScreen), findsOneWidget);
      expect(_held, findsNothing);
      await s.close(tester);
    });
  });
}
