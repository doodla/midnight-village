import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/night_card.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/role_sheet_body.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/sheet/became_samples.dart';
import '../../../helpers/shell_setup.dart';

/// A choose that closes the window: the server moves the table to the talk
/// as it takes the choose, so the dawn can come before the choose's answer
/// or just after it. Morning comes to this phone with everybody's all the same,
/// and its card stays over the talk until it was read or touched, then goes
/// into My night (24 December 2026: a board kept up at 0 s looked broken and
/// held up the table).

Finder get _held => find.byType(HeldFace);

/// The night's card, over the talk.
Finder get _letter => find.descendant(
  of: find.byType(CustomSingleChildLayout),
  matching: find.byType(HeldFace),
);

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

/// The talk is there with everybody's, this phone's card open over it; a touch
/// on its way as the talk came leaves it, "Ready to vote" is there, and the
/// next touch on it puts it into My night.
Future<void> _readOnTheTalk(WidgetTester tester, ShellSetup s) async {
  for (var i = 0; i < 20 && find.byType(SkyStage).evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 5));
  }
  expect(find.byType(SkyStage), findsOneWidget, reason: 'the dawn plays');
  await tester.pump(fingerFrame);
  expect(_letter, findsOneWidget, reason: 'it opens as the dawn begins');
  await pressAtLikeAFinger(tester, tester.getCenter(find.byType(TalkScreen)));
  await s.settle(tester);
  await tester.pump(const Duration(seconds: 3));
  await s.settle(tester);
  expect(find.byType(NightBoard), findsNothing, reason: 'nothing is kept');
  expect(_letter, findsOneWidget, reason: 'open until read');
  expect(_held, findsOneWidget, reason: 'the talk alone draws it');
  final ready = tester.widget<PrimaryButton>(find.byType(PrimaryButton).last);
  expect(ready.onPressed, isNotNull);
  await _fold(tester, s);
}

Future<void> _fold(WidgetTester tester, ShellSetup s) async {
  await pressLikeAFinger(tester, _letter);
  await s.settle(tester);
  await tester.pump(NightCardOver.goesIn);
  await tester.pump();
  expect(_held, findsNothing, reason: 'the touch puts it in');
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
    // Open as the day comes, it is there in every frame of it. (A copied
    // Insomniac's look is news: it comes out of My night.)
    if (open && role != RoleId.insomniac) {
      for (var ms = 0; ms < 3000; ms += 50) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(_held, findsWidgets, reason: 'no card $ms ms into the dawn');
      }
    }
    await _wait(tester, s);
    // A copied Insomniac looks as the night ends.
    if (open || role == RoleId.insomniac) {
      expect(_letter, findsOneWidget, reason: 'what she read, on the talk');
      await _fold(tester, s);
    }
    await _wait(tester, s);
    _expectAt(_Close.talk, 'the talk comes');
    expect(_letter, findsNothing);
  }
  await s.close(tester);
}

void main() {
  group('a result whose choose closes the window stays over the talk', () {
    for (final role in _roles) {
      testWidgets('${role.name}: the dawn before the answer', (tester) async {
        final (s, held) = await _pressed(tester, role);
        _dawn(s, recordedMe(role.talk));
        if (role.answer != null) held.releaseAll();
        await _readOnTheTalk(tester, s);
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
        await _readOnTheTalk(tester, s);
        await s.close(tester);
      });
    }

    for (final role in _roles) {
      testWidgets('${role.name}: tapped and never confirmed, played as the '
          'night ends', (tester) async {
        final s = await ShellSetup.pump(
          tester,
          recordedMe(role.night),
          learned: Cue.values.toSet(),
        );
        await s.settle(tester);
        s.answerPost('/night-results/seen/', 'game/night_results_seen');
        for (final pick in role.picks) {
          await pressLikeAFinger(tester, find.text(pick).last);
          await tester.pump();
        }
        _dawn(s, recordedMe(role.talk));
        await _wait(tester, s);
        expect(_letter, findsOneWidget, reason: 'out of My night');
        await _fold(tester, s);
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
        expect(_board.countdown?.secondsNow, 0);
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

    testWidgets('the Insomniac chooses nothing: her look comes out of My '
        'night as the talk stands', (tester) async {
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
      expect(_letter, findsOneWidget);
      await _fold(tester, s);
      await s.close(tester);
    });

    Future<ShellSetup> read(WidgetTester tester) async {
      final (s, held) = await _pressed(tester, _roles.first);
      held.releaseAll();
      await s.settle(tester);
      expect(_held, findsOneWidget);
      _dawn(s, recordedMe(_roles.first.talk));
      await s.settle(tester);
      await tester.pump(const Duration(seconds: 3));
      await s.settle(tester);
      return s;
    }

    final long = const Duration(seconds: 11);

    testWidgets('it goes into My night by itself once it was read', (
      tester,
    ) async {
      final s = await read(tester);
      await tester.pump(const Duration(seconds: 3));
      expect(_letter, findsOneWidget);
      await tester.pump(long);
      await tester.pump();
      await tester.pump(NightCardOver.goesIn + fingerFrame);
      await tester.pump();
      expect(_held, findsNothing);
      await s.close(tester);
    });

    testWidgets('a tap on it as the talk comes was meant for the night: it '
        'stays to be read', (tester) async {
      final (s, held) = await _pressed(tester, _roles.first);
      held.releaseAll();
      await s.settle(tester);
      _dawn(s, recordedMe(_roles.first.talk));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(tester.getCenter(_held.last));
      await s.settle(tester);
      await tester.pump(const Duration(seconds: 3));
      expect(_letter, findsOneWidget);
      await s.close(tester);
    });

    testWidgets('a finger resting on it keeps it; the lift puts it in', (
      tester,
    ) async {
      final s = await read(tester);
      await tester.pump(NightCardOver.firstMoment);
      final finger = await tester.startGesture(tester.getCenter(_letter));
      await tester.pump(long);
      await tester.pump(NightCardOver.goesIn);
      expect(_letter, findsOneWidget);
      await finger.up();
      await tester.pump();
      await tester.pump(NightCardOver.goesIn + fingerFrame);
      await tester.pump();
      expect(_held, findsNothing);
      await s.close(tester);
    });

    testWidgets('a held card recentres after a resize and tucks into the '
        'envelope at its new position', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      final s = await read(tester);
      await tester.pump(NightCardOver.firstMoment);
      final finger = await tester.startGesture(tester.getCenter(_letter));
      await tester.pump(fingerFrame);

      const larger = Size(412, 915);
      tester.view.physicalSize = larger;
      await tester.pump();
      await tester.pump(Motion.reveal);
      // Keep holding past the reading timer and the whole tuck.
      await tester.pump(long);
      await tester.pump(NightCardOver.goesIn);
      final card = tester.getRect(_letter);
      final note = tester.getRect(find.byType(SealedNote));
      expect(card.width, closeTo(HeldFace.widthFor(larger.width), 0.01));
      expect(card.center.dx, closeTo(larger.width / 2, 0.01));
      expect(card.bottom, lessThan(note.top));

      await finger.up();
      await tester.pump();
      // As the card slides behind the paper it straddles the mouth.
      await tester.pump(NightCardOver.goesIn * 0.6);
      final tucking = tester.getRect(_letter);
      expect(tucking.width, lessThan(note.width));
      expect(tucking.center.dx, closeTo(note.center.dx, 0.01));
      expect(tucking.top, lessThan(note.top));
      expect(tucking.bottom, greaterThan(note.top));
      await tester.pump(NightCardOver.goesIn);
      await tester.pump();
      expect(_held, findsNothing);
      expect(s.posts('/ready/'), 0);
      await s.close(tester);
    });

    testWidgets('"Ready to vote" answers the first touch under it', (
      tester,
    ) async {
      final s = await read(tester);
      s.answerPost('/ready/', 'game/ready_talk');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      expect(s.posts('/ready/'), 1);
      expect(_letter, findsOneWidget, reason: 'the card is still read');
      await s.settle(tester);
      await s.close(tester);
    });

    testWidgets('with reduce motion it stands over the talk at once; a touch '
        'puts it in, and the deck under it answers the next', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_seer'),
        learned: Cue.values.toSet(),
        disableAnimations: true,
      );
      await s.settle(tester);
      s.answerPost('/night-results/seen/', 'game/night_results_seen');
      _dawn(s, recordedMe('me_discussion_choose_seer'));
      await s.settle(tester);
      expect(find.byType(NightBoard), findsNothing);
      expect(_letter, findsOneWidget);
      await tester.pump(NightCardOver.firstMoment);
      await pressLikeAFinger(tester, _letter);
      await s.settle(tester);
      expect(_held, findsNothing);
      await pressLikeAFinger(tester, find.byType(DeckPile).first);
      await s.settle(tester);
      expect(find.byType(RoleSheetBody), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('a phone that sleeps through the dawn wakes with its card in '
        'My night; one that looked away and came back sees it', (tester) async {
      void app(List<AppLifecycleState> states) =>
          states.forEach(tester.binding.handleAppLifecycleStateChanged);
      const away = [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ];
      const back = [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ];
      for (final early in [true, false]) {
        final s = await ShellSetup.pump(
          tester,
          recordedMe('me_choose_prompt_insomniac'),
          learned: Cue.values.toSet(),
        );
        await s.settle(tester);
        s.answerPost('/night-results/seen/', 'game/night_results_seen');
        app(away);
        if (early) {
          app(back);
          s.resume();
          await s.settle(tester);
        }
        _dawn(s, recordedMe('me_discussion_choose_insomniac'));
        if (!early) {
          s.slept = const Duration(seconds: 40);
          app(back);
          s.resume();
        }
        await _wait(tester, s);
        expect(find.byType(TalkScreen), findsOneWidget);
        expect(_letter, early ? findsOneWidget : findsNothing);
        if (early) await _fold(tester, s);
        await s.close(tester);
      }
    });

    testWidgets('a phone that loads into the talk plays no card', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_discussion_choose_robber'),
        learned: Cue.values.toSet(),
      );
      await _wait(tester, s);
      expect(find.byType(TalkScreen), findsOneWidget);
      expect(_held, findsNothing);
      await s.close(tester);
    });

    testWidgets('a tap on My night shows it for a moment, then it covers', (
      tester,
    ) async {
      final s = await read(tester);
      await tester.pump(NightCardOver.firstMoment);
      await _fold(tester, s);
      final panel = find.byType(MyNightPanel);
      Future<void> tap() async {
        await pressLikeAFinger(tester, find.byType(SealedNote));
        await tester.pump();
        await tester.pump();
      }

      await tap();
      expect(panel, findsOneWidget);
      await tester.pump(const Duration(seconds: 16));
      await tester.pump();
      expect(panel, findsNothing, reason: 'by itself');
      await tap();
      expect(panel, findsOneWidget);
      await tap();
      expect(panel, findsNothing, reason: 'the next touch');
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

  /// [check], its phone closed whatever it finds.
  Future<void> end(
    WidgetTester tester,
    ShellSetup s,
    void Function() check,
  ) async {
    try {
      check();
    } finally {
      await tester.pump(const Duration(seconds: 25));
      await s.close(tester);
    }
  }

  testWidgets('a card put away by a finger still down as the dawn comes '
      'does not come back', (tester) async {
    final (s, held) = await _pressed(tester, _roles.first);
    held.releaseAll();
    await s.settle(tester);
    final finger = await tester.startGesture(const Offset(10, 300));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 20));
    expect(_held, findsNothing, reason: 'the touch put it away');
    _dawn(s, recordedMe(_roles.first.talk));
    await tester.pump(const Duration(milliseconds: 40));
    await finger.up();
    await _wait(tester, s);
    final back = _letter.evaluate().length;
    await end(tester, s, () => expect(back, 0, reason: 'it came back'));
  });

  testWidgets('a card open on a board kept from window 1 stays through '
      'the dawn', (tester) async {
    final (s, _) = await _pressed(tester, _followUp);
    s.answerPost('/night-results/seen/', 'game/night_results_seen');
    final w2 = recordedMe(_followUp.talk);
    s.answerMe(w2);
    s.ws
      ..addServerEvent(
        ContractSamples.map('ws/game/night_window_2_doppelganger'),
      )
      ..addServerEvent(GameEvents.ownView(w2));
    await _wait(tester, s);
    expect(_held, findsOneWidget, reason: 'open on the kept board');
    _dawn(s, recordedMe('me_discussion_choose_doppelganger'));
    var gone = 0;
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (_held.evaluate().isEmpty) gone += 100;
    }
    await end(tester, s, () => expect(gone, 0, reason: 'ms with no card'));
  });

  testWidgets('slept through the dawn, the view and the read before one '
      'frame: no card', (tester) async {
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_insomniac'),
      learned: Cue.values.toSet(),
    );
    await s.settle(tester);
    s.answerPost('/night-results/seen/', 'game/night_results_seen');
    const l = AppLifecycleState.values;
    for (final x in [l[2], l[3], l[4], l[3], l[2], l[1]]) {
      if (x == l[3] && tester.binding.lifecycleState == l[4]) {
        s.answerMe(recordedMe('me_discussion_choose_insomniac'));
      }
      tester.binding.handleAppLifecycleStateChanged(x);
    }
    s.slept = const Duration(seconds: 40);
    s.ws.addServerEvent(
      GameEvents.ownView(recordedMe('me_discussion_choose_insomniac')),
    );
    s.resume();
    await tester.idle();
    await tester.idle();
    await _wait(tester, s);
    final n = _letter.evaluate().length;
    await end(tester, s, () => expect(n, 0, reason: 'a card played'));
  });

  testWidgets('awake, offline 40 s across the dawn, reconnected into the '
      'talk: no card', (tester) async {
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_insomniac'),
      learned: Cue.values.toSet(),
    );
    await s.settle(tester);
    s.socket(connected: true);
    await s.settle(tester);
    s.answerPost('/night-results/seen/', 'game/night_results_seen');
    s.failMe();
    s.http.answer('GET', '/me/table/', 'Server Error', status: 503);
    s.socket(connected: false);
    for (var i = 0; i < 40; i++) {
      s.waited += const Duration(seconds: 1);
      await tester.pump(const Duration(seconds: 1));
    }
    s.answerMe(recordedMe('me_discussion_choose_insomniac'));
    s.socket(connected: true);
    await _wait(tester, s);
    final n = _letter.evaluate().length;
    await end(tester, s, () => expect(n, 0, reason: 'a card played'));
  });

  for (final slow in [true, false]) {
    testWidgets('at the table, one ${slow ? 'slow' : 'failed'} read just '
        'before the dawn: the card still comes', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_insomniac'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.answerPost('/night-results/seen/', 'game/night_results_seen');
      final held = slow
          ? s.http.hold(method: 'GET', path: '/onuw/games/${s.gameId}/me/')
          : null;
      if (!slow) s.failMe();
      s.resume();
      s.waited = Duration(seconds: slow ? 3 : 0);
      await tester.pump(Duration(milliseconds: slow ? 3000 : 20));
      _dawn(s, recordedMe('me_discussion_choose_insomniac'));
      await tester.pump(const Duration(milliseconds: 50));
      held?.releaseAll();
      await _wait(tester, s);
      await end(tester, s, () => expect(_letter, findsOneWidget));
    });
  }

  group('news nobody pressed for', () {
    Future<ShellSetup> news(WidgetTester tester, {bool still = false}) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_insomniac'),
        learned: Cue.values.toSet(),
        disableAnimations: still,
      );
      await s.settle(tester);
      s
        ..answerPost('/night-results/seen/', 'game/night_results_seen')
        ..answerPost('/ready/', 'game/ready_talk');
      _dawn(s, recordedMe('me_discussion_choose_insomniac'));
      await _wait(tester, s);
      return s;
    }

    for (final still in [false, true]) {
      final how = still ? ', with reduce motion' : '';
      testWidgets('waits for a minute untouched, then goes at the first touch '
          'anywhere$how', (tester) async {
        final s = await news(tester, still: still);
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(_letter, findsOneWidget);
        await pressLikeAFinger(tester, find.byType(ClockBanner));
        await _wait(tester, s);
        await end(tester, s, () {
          expect(_letter, findsNothing);
          expect(s.posts('/ready/'), 0);
        });
      });

      testWidgets('a touch on Ready is Ready, and the card goes$how', (
        tester,
      ) async {
        final s = await news(tester, still: still);
        await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
        await _wait(tester, s);
        await end(tester, s, () {
          expect(s.posts('/ready/'), 1);
          expect(_letter, findsNothing);
        });
      });

      testWidgets('is hidden while the app is away, and there again when it is '
          'back$how', (tester) async {
        final s = await news(tester, still: still);
        void app(AppLifecycleState state) =>
            tester.binding.handleAppLifecycleStateChanged(state);
        app(AppLifecycleState.inactive);
        await tester.pump();
        expect(_letter, findsNothing);
        app(AppLifecycleState.resumed);
        await _wait(tester, s);
        await end(tester, s, () => expect(_letter, findsOneWidget));
      });

      testWidgets('a tap on the envelope puts it in and opens nothing$how', (
        tester,
      ) async {
        final s = await news(tester, still: still);
        await pressLikeAFinger(tester, find.byType(SealedNote));
        await _wait(tester, s);
        await end(tester, s, () {
          expect(_letter, findsNothing);
          expect(find.byType(MyNightPanel), findsNothing);
        });
      });
    }
  });

  testWidgets('a tap on the envelope puts the card in, and opens nothing '
      'under it; the vote takes a card away', (tester) async {
    for (final vote in [false, true]) {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_insomniac'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.answerPost('/night-results/seen/', 'game/night_results_seen');
      _dawn(s, recordedMe('me_discussion_choose_insomniac'));
      await _wait(tester, s);
      expect(_letter, findsOneWidget);
      if (vote) {
        final me = recordedMe('me_voting_untimed')
          ..['game_id'] = s.me['game_id']
          ..['player_id'] = s.me['player_id'];
        s.answerMe(me);
        s.ws.addServerEvent(GameEvents.ownView(me));
      } else {
        await pressLikeAFinger(tester, find.byType(SealedNote));
      }
      await tester.pump();
      await tester.pump(NightCardOver.goesIn);
      await _wait(tester, s);
      await end(tester, s, () {
        expect(_letter, findsNothing);
        expect(find.byType(MyNightPanel), findsNothing);
      });
    }
  });
}
