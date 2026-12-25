import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/tap_sending.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/extra_time.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/shell_setup.dart';
import '../../../helpers/shell_picks.dart';

// A card tapped and not confirmed, on the whole screen: it goes to the server
// with no sign, the title at 0 says that it counts, and when the server plays
// it the player hears the same as after Choose.

Future<ShellSetup> _night(
  WidgetTester tester,
  String sample, {
  Duration left = Duration.zero,
  void Function(ShellSetup s, Map<String, dynamic> me) server = takesPicks,
  HealTiming timing = testHealTiming,
}) async {
  final me = recordedMe(sample);
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    clock: DateTime.parse(me['deadline'] as String).subtract(left),
    healTiming: timing,
    before: (s) => server(s, me),
  );
  await s.settle(tester);
  return s;
}

Finder _title(String words) =>
    find.descendant(of: find.byType(ClockBanner), matching: find.text(words));

Future<void> _tap(WidgetTester tester, String caption) => pressLikeAFinger(
  tester,
  find.ancestor(of: find.text(caption), matching: find.byType(FaceDownCard)),
);

List<String?> _lifted(WidgetTester tester) => [
  for (final card in tester.widgetList<FaceDownCard>(find.byType(FaceDownCard)))
    if (card.selected) card.semanticLabel,
];

PrimaryButton _button(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.byType(PrimaryButton).last);

/// The server ends the turn: the table is at the talk, as [talk] says.
Future<void> _dawn(WidgetTester tester, ShellSetup s, String talk) async {
  final me = ContractSamples.map('http/game/$talk');
  s
    ..answerPost('/night-results/seen/', 'game/night_results_seen')
    ..answerMe(me)
    ..ws.addServerEvent(GameEvents.ownView(me))
    ..ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
  await s.settle(tester);
}

/// The talk is up and the board gone from under it (the dawn is a crossfade).
Future<void> _untilTalk(WidgetTester tester) async {
  for (var i = 0; i < 100 && find.byType(NightBoard).evaluate().isNotEmpty;) {
    await tester.pump(const Duration(milliseconds: 100));
    i++;
  }
  expect(find.byType(NightBoard), findsNothing);
  expect(find.byType(TalkScreen), findsOneWidget);
}

void main() {
  testWidgets('one card: at 0 it says that it counts, once the server has it', (
    tester,
  ) async {
    final s = await _night(tester, 'me_choose_prompt_robber');
    final way = s.http.hold(method: 'POST', path: picksPath(s));
    await _tap(tester, 'Ana');
    await tester.pump();
    expect(_title(NightCopy.momentLeft), findsOneWidget);
    way.releaseAll();
    await s.settle(tester);
    expect(_title(NightCopy.cardCounts), findsOneWidget);
    expect(_button(tester).onPressed, isNotNull);
    expect(_lifted(tester), ['Ana']);
    // Put back like any other tap.
    s.http.stopHolding(method: 'POST', path: picksPath(s));
    await _tap(tester, 'Ana');
    await s.settle(tester);
    expect(_lifted(tester), isEmpty);
    expect(
      _title('${NightCopy.momentLeft} ${NightCopy.momentNone}'),
      findsOneWidget,
    );
    expect((s.http.picks.last.data as Map)['picks'], isEmpty);
    expect(s.posts('/action/'), 0);
    await s.close(tester);
  });

  testWidgets('two cards count together, one of two does not', (tester) async {
    final s = await _night(tester, 'me_choose_prompt_troublemaker');
    await _tap(tester, 'Ana');
    await s.settle(tester);
    expect(
      _title('${NightCopy.momentLeft} ${NightCopy.momentMore}'),
      findsOneWidget,
    );
    await _tap(tester, 'Ben');
    await s.settle(tester);
    expect(_title(NightCopy.cardsCount), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('while the clock runs nothing is said of it', (tester) async {
    final s = await _night(
      tester,
      'me_choose_prompt_robber',
      left: const Duration(seconds: 20),
    );
    await _tap(tester, 'Ana');
    await s.settle(tester);
    expect(s.http.picks, hasLength(1));
    expect(_title(NightCopy.robberTitle), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('the page opened again: the cards are lifted as they were left, '
      'and a tap puts one back', (tester) async {
    final me = recordedMe('me_choose_prompt_robber');
    final ana = (me['players'] as List).cast<Map<String, dynamic>>().firstWhere(
      (player) => player['display_name'] == 'Ana',
    );
    final s = await _night(
      tester,
      'me_choose_prompt_robber',
      server: (s, me) {
        takesPicks(s, me);
        serverHas(s, me, [
          {'player_id': ana['player_id']},
        ]);
      },
    );
    expect(_lifted(tester), ['Ana']);
    expect(_title(NightCopy.cardCounts), findsOneWidget);
    expect(s.http.picks, isEmpty);
    await _tap(tester, 'Ana');
    await s.settle(tester);
    expect(_lifted(tester), isEmpty);
    await s.close(tester);
  });

  testWidgets('a Robber whose tapped card was played: her new card opens by '
      'itself, and the touch leads to the talk, as after Choose', (
    tester,
  ) async {
    final s = await _night(tester, 'me_choose_prompt_robber');
    await _tap(tester, 'Ana');
    await s.settle(tester);
    await _dawn(tester, s, 'me_discussion_choose_robber');
    expect(s.posts('/action/'), 0);
    expect(find.byType(NightBoard), findsOneWidget);
    expect(find.byType(HeldFace), findsOneWidget);
    expect(_button(tester).label, NightCopy.joinTheTalk);
    expect(_lifted(tester), ['Ana']);
    await pressAtLikeAFinger(tester, const Offset(10, 300));
    await _untilTalk(tester);
    await s.close(tester);
  });

  testWidgets('a Seer with one center card of two: it is never said to count, '
      'no card opens, and her night says that she did nothing', (tester) async {
    final s = await _night(tester, 'me_choose_prompt_seer');
    await _tap(tester, NightCopy.left);
    await s.settle(tester);
    expect((s.http.picks.single.data as Map)['picks'], hasLength(1));
    expect(
      _title('${NightCopy.momentLeft} ${NightCopy.momentMore}'),
      findsOneWidget,
    );
    expect(_button(tester).label, NightCopy.chooseMore);
    expect(_button(tester).phase, ButtonPhase.locked);

    final me = ContractSamples.map(
      'http/game/me_discussion_choose_seer_timed_out',
    );
    s
      ..answerPost('/night-results/seen/', 'game/night_results_seen')
      ..answerMe(me)
      ..ws.addServerEvent(GameEvents.ownView(me))
      ..ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
    for (var i = 0; i < 200; i++) {
      await tester.pump(fingerFrame);
      expect(find.textContaining(NightCopy.cardCounts), findsNothing);
      expect(find.textContaining(NightCopy.cardsCount), findsNothing);
      expect(find.byType(HeldFace), findsNothing);
      if (find.byType(NightBoard).evaluate().isEmpty) break;
    }
    await _untilTalk(tester);
    final finger = await holdDown(tester, find.byType(SealedNote));
    expect(find.text(SawCopy.didNothing, findRichText: true), findsOneWidget);
    await finger.up();
    await s.settle(tester);
    await s.close(tester);
  });

  testWidgets('nothing tapped: the talk comes at once', (tester) async {
    final s = await _night(tester, 'me_choose_prompt_robber');
    await _dawn(tester, s, 'me_discussion_choose_robber');
    await _untilTalk(tester);
    await s.close(tester);
  });

  testWidgets('an older server: the board as it was, asked once', (
    tester,
  ) async {
    final s = await _night(
      tester,
      'me_choose_prompt_troublemaker',
      server: (s, me) => answerExtraTime(s, withExtraTime(me)),
    );
    for (final name in ['Ana', 'Ben']) {
      await _tap(tester, name);
      await s.settle(tester);
    }
    expect(s.http.picks, hasLength(1));
    expect(_title(NightCopy.momentLeft), findsOneWidget);
    expect(_button(tester).onPressed, isNotNull);
    await s.close(tester);
  });

  // With the app's own times: what the phone reads meanwhile is the reads
  // past a deadline, as before, and nothing of the tapped card's.
  group('a phone forgotten on the night board for hours', () {
    const timing = HealTiming();

    Future<void> hours(WidgetTester tester, int count) async {
      for (var i = 0; i < count * 60; i++) {
        await tester.pump(const Duration(minutes: 1));
      }
    }

    testWidgets('a card the server has is not sent again', (tester) async {
      final s = await _night(tester, 'me_choose_prompt_robber', timing: timing);
      await _tap(tester, 'Ana');
      await s.settle(tester);
      await hours(tester, 3);
      expect(s.http.picks, hasLength(1));
      expect(s.posts('/action/'), 0);
      expect(_lifted(tester), ['Ana']);
      await s.close(tester);
    });

    testWidgets('one that never gets through, though all else does, comes to '
        'rest, and is gone with its turn', (tester) async {
      final s = await _night(tester, 'me_choose_prompt_robber', timing: timing);
      final way = s.http.hold(method: 'POST', path: picksPath(s));
      await _tap(tester, 'Ana');
      await hours(tester, 1);
      final sent = s.http.picks.length;
      expect(sent, lessThan(TapSending.mostPicks));
      await hours(tester, 3);
      expect(s.http.picks, hasLength(sent));
      NightBoard board() => tester.widget(find.byType(NightBoard));
      expect(board().choose, ChooseState.none);
      expect(_button(tester).onPressed, isNotNull);
      await _dawn(tester, s, 'me_discussion_choose_robber');
      s.http.stopHolding(method: 'POST', path: picksPath(s));
      way.releaseAll();
      s.resume();
      await s.settle(tester);
      expect(s.http.picks, hasLength(sent));
      await s.close(tester);
    });
  });
}
