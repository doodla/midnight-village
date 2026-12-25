import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../test/helpers/finger.dart';
import '../test/helpers/game_events.dart';
import '../test/helpers/sheet/sheet_data.dart' as sheet;
import '../test/helpers/shell_setup.dart';

/// 06 kept past the window's close: the Robber's Choose ended the window and
/// the talk came before its answer. The board stays on her turn, its clock
/// run out, her new card open by itself until her touch.
Future<void> pumpNightRobberKeptAtDawn(WidgetTester tester) =>
    _keptAtDawn(tester, _robber);

/// The same, with the phone's reduced motion on.
Future<void> pumpNightRobberKeptAtDawnStill(WidgetTester tester) =>
    _keptAtDawn(tester, _robber, disableAnimations: true);

/// The same on the Drunk's phone: her swap with the middle card, and no card.
/// No answer is recorded for the Drunk: hers stays out, behind a stand-in
/// that is never served.
Future<void> pumpNightDrunkKeptAtDawn(WidgetTester tester) =>
    _keptAtDawn(tester, (
      night: 'me_choose_prompt_drunk',
      talk: 'me_discussion_choose_drunk',
      answer: 'game/choose_submitted_villager',
      pick: NightCopy.middle,
    ));

typedef _Turn = ({String night, String talk, String answer, String pick});

final _Turn _robber = (
  night: 'me_choose_prompt_robber',
  talk: 'me_discussion_choose_robber',
  answer: 'game/choose_submitted_robber',
  pick: sheet.ana.name,
);

Future<void> _keptAtDawn(
  WidgetTester tester,
  _Turn turn, {
  bool disableAnimations = false,
}) async {
  final setup = await ShellSetup.pump(
    tester,
    sheet.recordedMe(turn.night),
    learned: const {Cue.hold},
    disableAnimations: disableAnimations,
  );
  await setup.settle(tester);
  setup
    ..answerPost('/action/', turn.answer)
    ..answerPost('/night-results/seen/', 'game/night_results_seen');
  setup.http.hold(method: 'POST', path: '/onuw/games/${setup.gameId}/action/');
  await pressLikeAFinger(tester, find.text(turn.pick).last);
  await tester.pump();
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
  await tester.pump();
  final day = sheet.recordedMe(turn.talk);
  setup.answerMe(day);
  setup.ws
    ..addServerEvent(GameEvents.ownView(day))
    ..addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
  await setup.settle(tester);
}
