import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/sheet/became_samples.dart';
import '../../../helpers/shell_setup.dart';

/// A choose that closes the window: the server moves the table to the talk
/// as it takes the choose, so the dawn can come before the choose's answer
/// or just after it. The result still opens on the board by itself and
/// stays until the player's touch (owner, 4 December 2026: "Delaying
/// information is not a good thing").

Finder get _held => find.byType(HeldFace);

NightBoard get _board =>
    find.byType(NightBoard).evaluate().single.widget as NightBoard;

/// A role's board, talk and choose answer. No answer is recorded for the
/// Drunk or a lone Werewolf ([answer] null): theirs stays out, behind a
/// stand-in that is never served.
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
];

/// The Robber picks herself: she keeps her card and learns nothing.
const _Role _keeps = (
  name: 'the Robber keeps her card',
  night: 'me_choose_prompt_robber_keeps',
  talk: 'me_discussion_choose_robber_keeps',
  answer: 'game/choose_submitted_robber_keeps',
  picks: [NightCopy.you],
);

/// The Doppelganger's follow-up as the copied Seer; window 2 is the next
/// view, where she has nothing to choose.
const _Role _followUp = (
  name: "the Doppelganger's Seer",
  night: 'me_choose_doppelganger_followup',
  talk: 'me_window_2_doppelganger_acted',
  answer: 'game/choose_submitted_doppelganger_followup',
  picks: [NightCopy.left, NightCopy.middle],
);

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

/// The result read, the finger lifts and the dawn plays from the board as it
/// was read: never under the result while it is open.
Future<void> _touchToTalk(WidgetTester tester, ShellSetup s) async {
  expect(find.byType(SkyStage), findsNothing, reason: 'no dawn under it');
  final finger = await tester.startGesture(const Offset(10, 300));
  await tester.pump(const Duration(milliseconds: 500));
  await s.settle(tester);
  expect(_held, findsNothing, reason: 'the touch puts the result away');
  expect(
    find.byType(NightBoard),
    findsOneWidget,
    reason: 'the dawn waits for the finger to lift',
  );
  expect(find.byType(SkyStage), findsNothing, reason: 'nor under the touch');
  await finger.up();
  for (var i = 0; i < 20 && find.byType(SkyStage).evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 5));
  }
  expect(find.byType(SkyStage), findsOneWidget, reason: 'the dawn plays');
  expect(find.byType(NightBoard), findsOneWidget, reason: 'from the board');
  expect(_held, findsNothing, reason: 'the result put away');
  await s.settle(tester);
  await tester.pump(const Duration(seconds: 3));
  await s.settle(tester);
  expect(_held, findsNothing);
  expect(find.byType(NightBoard), findsNothing);
  expect(find.byType(TalkScreen), findsOneWidget);
}

/// The Doppelganger's nights, her window closing under a card that is up or
/// with nothing up: the board outlives the window exactly while she reads.
enum _Close { windowTwo, talk }

/// What she picks as the copy that acts at once: her act, then her pass.
const _herPicks = {
  RoleId.seer: [NightCopy.left, NightCopy.middle],
  RoleId.robber: ['Cleo'],
  RoleId.troublemaker: ['Cleo', 'Esme'],
  RoleId.drunk: [NightCopy.middle],
};

Future<void> _choose(WidgetTester tester, List<String> picks) async {
  for (final pick in picks) {
    await pressLikeAFinger(tester, find.text(pick).last);
    await tester.pump();
  }
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
}

Future<void> _touch(WidgetTester tester, ShellSetup s) async {
  await pressAtLikeAFinger(tester, const Offset(10, 300));
  await s.settle(tester);
}

Future<void> _wait(WidgetTester tester, ShellSetup s) async {
  await s.settle(tester);
  await tester.pump(const Duration(seconds: 3));
  await s.settle(tester);
}

/// Her look sent and answered: the role she is now is up.
Future<ShellSetup> _herLook(WidgetTester tester, RoleId role) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_doppelganger_look'),
    learned: Cue.values.toSet(),
  );
  await s.settle(tester);
  s
    ..answerPost('/action/', 'game/choose_submitted_doppelganger_look')
    ..answerMe(lookAnswered(role));
  await _choose(tester, [copiedName(role)]);
  await s.settle(tester);
  expect(_held, findsOneWidget, reason: 'the role she is now opens');
  return s;
}

/// Her copy's own turn, taken or passed. Its answer brings what it settled; no
/// answer is recorded with a Drunk's card, so hers comes as the window closes.
Future<void> _herTurn(
  WidgetTester tester,
  ShellSetup s,
  RoleId role,
  HerTurn turn,
) async {
  if (!actsAtOnce.contains(role)) return;
  final told = herEntries(role, turn, until: 1);
  final results = role == RoleId.drunk ? [told.first] : told;
  s.http.answer(
    'POST',
    '/onuw/games/${s.gameId}/action/',
    ContractSamples.map('http/game/choose_submitted_doppelganger_followup')
      ..['night_results'] = results,
  );
  final after = afterLook(role)..['night_results'] = results;
  (after['action_prompt'] as Map)
    ..['chosen'] = 2
    ..['chooses_left'] = 0;
  s.answerMe(after);
  await _choose(
    tester,
    turn == HerTurn.acted ? _herPicks[role]! : [NightCopy.you],
  );
  await s.settle(tester);
}

void _windowTwoOpens(ShellSetup s, Map<String, dynamic> me) {
  s.answerMe(me);
  s.ws
    ..addServerEvent(ContractSamples.map('ws/game/night_window_2_doppelganger'))
    ..addServerEvent(GameEvents.ownView(me));
}

/// The kept board counts the stage that is running now.
void _expectClockOf(String view) => expect(
  _board.countdown?.deadline,
  DateTime.parse(recordedMe(view)['deadline'] as String),
);

/// Nothing is open, and the phone shows where the table is.
void _expectAt(_Close close, String reason) {
  expect(_held, findsNothing, reason: reason);
  switch (close) {
    case _Close.windowTwo:
      expect(_board.prompt.window, 2, reason: reason);
      expect(_board.countdown?.secondsNow, isNot(0), reason: reason);
    case _Close.talk:
      expect(find.byType(NightBoard), findsNothing, reason: reason);
      expect(find.byType(TalkScreen), findsOneWidget, reason: reason);
  }
}

Future<void> _herNight(
  WidgetTester tester,
  RoleId role,
  HerTurn turn,
  _Close close, {
  required bool reading,
}) async {
  final timedOut = turn == HerTurn.lookTimedOut;
  late final ShellSetup s;
  if (timedOut) {
    s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_doppelganger_look'),
      learned: Cue.values.toSet(),
    );
    await s.settle(tester);
  } else {
    s = await _herLook(tester, role);
    // A card never put away while her new role's time ran out is a pass too.
    if (turn == HerTurn.acted || !reading) {
      await _touch(tester, s);
      expect(_held, findsNothing);
      await _herTurn(tester, s, role, turn);
      if (!reading && _held.evaluate().isNotEmpty) await _touch(tester, s);
      expect(
        _held,
        reading && actsAtOnce.contains(role) && role != RoleId.drunk
            ? findsOneWidget
            : findsNothing,
      );
    }
  }
  s.answerPost('/night-results/seen/', 'game/night_results_seen');

  var open = _held.evaluate().isNotEmpty;
  _windowTwoOpens(s, herWindowTwo(role, turn));
  await _wait(tester, s);
  // The look the server made comes now, and a Drunk's card.
  final comesNow = timedOut || role == RoleId.drunk;
  open = open || comesNow;
  expect(_held, open ? findsOneWidget : findsNothing, reason: 'window 2 opens');
  if (open && (close == _Close.windowTwo || !reading)) {
    await _touch(tester, s);
    await _wait(tester, s);
    open = false;
  }
  if (!open) _expectAt(_Close.windowTwo, 'nothing is up: the table moves on');

  if (close == _Close.talk) {
    _dawn(s, herTalk(role, turn));
    await _wait(tester, s);
    if (open) {
      expect(_held, findsOneWidget, reason: 'the talk waits for her touch');
      expect(find.byType(TalkScreen), findsNothing);
      expect(
        find.descendant(of: _held, matching: find.text(NightCopy.youAreNow)),
        role == RoleId.robber && turn == HerTurn.acted || role == RoleId.drunk
            ? findsNothing
            : findsOneWidget,
        reason: 'the dawn leaves what she reads true',
      );
      await _touch(tester, s);
      await _wait(tester, s);
    }
    await _wait(tester, s);
    _expectAt(_Close.talk, 'nothing is up: the talk comes');
  }
  await s.close(tester);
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
        _expectClockOf(role.talk);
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
        _expectClockOf(role.talk);
        expect(find.byType(NightBoard), findsOneWidget);
        await _touchToTalk(tester, s);
        await s.close(tester);
      });
    }

    testWidgets('the Robber keeps her card: nothing to read, the talk comes '
        'at once, before the answer', (tester) async {
      final (s, held) = await _pressed(tester, _keeps);
      _dawn(s, recordedMe(_keeps.talk));
      await s.settle(tester);
      expect(_held, findsNothing, reason: 'nothing opens');
      await tester.pump(Motion.dawn);
      expect(find.byType(NightBoard), findsNothing);
      expect(find.byType(TalkScreen), findsOneWidget);
      held.releaseAll();
      await s.settle(tester);
      expect(find.byType(TalkScreen), findsOneWidget);
      expect(_held, findsNothing);
      await s.close(tester);
    });

    for (final answerFirst in [false, true]) {
      testWidgets("the Doppelganger's follow-up: window 2 waits for her touch "
          '(${answerFirst ? 'the answer first' : 'window 2 first'})', (
        tester,
      ) async {
        final (s, held) = await _pressed(tester, _followUp);
        if (answerFirst) {
          held.releaseAll();
          await tester.pump();
          await tester.pump();
        }
        s.answerMe(recordedMe(_followUp.talk));
        s.ws.addServerEvent(
          ContractSamples.map('ws/game/night_window_2_doppelganger'),
        );
        s.ws.addServerEvent(GameEvents.ownView(recordedMe(_followUp.talk)));
        await s.settle(tester);
        if (!answerFirst) held.releaseAll();
        await s.settle(tester);
        await tester.pump(const Duration(seconds: 3));
        await s.settle(tester);
        expect(_held, findsOneWidget, reason: 'her look stays until a touch');
        expect(_board.prompt.window, 1);
        _expectClockOf(_followUp.talk);
        final finger = await tester.startGesture(const Offset(10, 300));
        await tester.pump(const Duration(milliseconds: 500));
        await s.settle(tester);
        expect(_held, findsNothing, reason: 'the touch puts it away');
        expect(_board.prompt.window, 1, reason: 'window 2 waits for the lift');
        await finger.up();
        await s.settle(tester);
        await tester.pump(const Duration(seconds: 3));
        await s.settle(tester);
        expect(_board.prompt.window, 2);
        expect(_board.prompt.sleeps, isTrue);
        expect(_held, findsNothing);
        await s.close(tester);
      });
    }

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

  group('the Doppelganger: the board outlives its window while she reads, and '
      'no longer', () {
    for (final role in copiedNights.keys) {
      for (final turn in HerTurn.values) {
        if (turn == HerTurn.passed && !actsAtOnce.contains(role)) continue;
        for (final close in _Close.values) {
          for (final reading in [true, false]) {
            testWidgets('${role.name}, ${turn.name}, to ${close.name}, '
                '${reading ? 'a card up' : 'nothing up'}', (tester) async {
              await _herNight(tester, role, turn, close, reading: reading);
            });
          }
        }
      }
    }
  });
}
