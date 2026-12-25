import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../test/helpers/contract/contract_samples.dart';
import '../test/helpers/finger.dart';
import '../test/helpers/game_events.dart';
import '../test/helpers/mock_http_client.dart';
import '../test/helpers/sheet/became_samples.dart';
import '../test/helpers/sheet/sheet_data.dart' as sheet;
import '../test/helpers/shell_setup.dart';

/// 06 kept past the window's close: the Robber's Choose ended the window and
/// the talk came before its answer. The board stays on her turn, her new card
/// open by itself until her touch; the button says where that leads.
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

/// The same as the night's second turn opens over the Doppelganger's two
/// cards: her touch leads back to sleep.
Future<void> pumpNightBackToSleep(WidgetTester tester) async {
  final setup = await ShellSetup.pump(
    tester,
    sheet.recordedMe('me_choose_doppelganger_followup'),
    learned: const {Cue.hold},
  );
  await setup.settle(tester);
  setup
    ..answerPost('/action/', 'game/choose_submitted_doppelganger_followup')
    ..answerPost('/night-results/seen/', 'game/night_results_seen');
  for (final card in [NightCopy.left, NightCopy.middle]) {
    await pressLikeAFinger(tester, find.text(card).last);
    await tester.pump();
  }
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
  await tester.pump();
  final asleep = herWindowTwo(RoleId.seer, HerTurn.acted);
  setup.answerMe(asleep);
  setup.ws
    ..addServerEvent(ContractSamples.map('ws/game/night_window_2_doppelganger'))
    ..addServerEvent(GameEvents.ownView(asleep));
  await setup.settle(tester);
}

/// The same where that turn is her own: she copied a Werewolf and is alone.
/// Her look's card is up over a board that asks for a card.
Future<void> pumpNightTakeMyTurn(WidgetTester tester) async {
  final setup = await ShellSetup.pump(
    tester,
    sheet.recordedMe('me_choose_prompt_doppelganger_look'),
    learned: const {Cue.hold},
  );
  await setup.settle(tester);
  final looked = lookAnswered(RoleId.werewolf);
  setup
    ..answerMe(looked)
    ..answerPost('/night-results/seen/', 'game/night_results_seen')
    ..http.answer('POST', '/onuw/games/${setup.gameId}/action/', {
      ...ContractSamples.map('http/game/choose_submitted_doppelganger_look'),
      'night_results': [(looked['night_results'] as List).first],
      'chooses_left': 0,
    });
  await pressLikeAFinger(tester, find.text(copiedName(RoleId.werewolf)).last);
  await tester.pump();
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
  await setup.settle(tester);
  final hers = herLoneWindowTwo();
  setup.answerMe(hers);
  setup.ws
    ..addServerEvent(ContractSamples.map('ws/game/night_window_2_doppelganger'))
    ..addServerEvent(GameEvents.ownView(hers));
  await setup.settle(tester);
}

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
