import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../test/helpers/finger.dart';
import '../test/helpers/game_events.dart';
import '../test/helpers/sheet/sheet_data.dart' as sheet;
import '../test/helpers/shell_setup.dart';

/// 08 as the Robber's Choose ended the night and the talk came before its
/// answer: her new card, out of My night, over the talk until it is read.
Future<void> pumpTalkCardRobber(WidgetTester tester) =>
    _cardAtDawn(tester, _robber);

/// The same, her card open on the night board before the day came: it lies
/// where it lay there.
Future<void> pumpTalkCardCarried(WidgetTester tester) =>
    _cardAtDawn(tester, _robber, answered: true);

/// The same, with the phone's reduced motion on.
Future<void> pumpTalkCardRobberStill(WidgetTester tester) =>
    _cardAtDawn(tester, _robber, disableAnimations: true);

/// The same on the Drunk's phone: her swap with the middle card, and no card.
/// No answer is recorded for the Drunk: hers stays out, behind a stand-in
/// that is never served.
Future<void> pumpTalkCardDrunk(WidgetTester tester) => _cardAtDawn(tester, (
  night: 'me_choose_prompt_drunk',
  talk: 'me_discussion_choose_drunk',
  answer: 'game/choose_submitted_villager',
  pick: NightCopy.middle,
));

/// The same on the Insomniac's phone, who chose nothing: her look.
Future<void> pumpTalkCardInsomniac(WidgetTester tester) => _cardAtDawn(tester, (
  night: 'me_choose_prompt_insomniac',
  talk: 'me_discussion_choose_insomniac',
  answer: 'game/choose_submitted_villager',
  pick: null,
));

/// The longest card: a Doppelganger who copied the Seer and looked at two
/// center cards.
Future<void> pumpTalkCardDoppelgangerSeer(WidgetTester tester) =>
    _cardAtDawn(tester, (
      night: 'me_choose_doppelganger_followup',
      talk: 'me_discussion_choose_doppelganger',
      answer: 'game/choose_submitted_doppelganger_followup',
      pick: null,
    ));

/// A Minion who tapped "Who's with you?" as the night ended: the card goes on
/// from where it lay, the lowest one.
Future<void> pumpTalkCardMinion(WidgetTester tester) =>
    pumpTalkCardLooked(tester, 'minion');

/// The same for any [role] with nothing to choose, by its sample's name.
Future<void> pumpTalkCardLooked(WidgetTester tester, String role) =>
    _cardAtDawn(tester, (
      night: 'me_choose_prompt_$role',
      talk: 'me_discussion_choose_$role',
      answer: 'game/choose_submitted_villager',
      pick: null,
    ), looks: true);

typedef _Turn = ({String night, String talk, String answer, String? pick});

final _Turn _robber = (
  night: 'me_choose_prompt_robber',
  talk: 'me_discussion_choose_robber',
  answer: 'game/choose_submitted_robber',
  pick: sheet.ana.name,
);

Future<void> _cardAtDawn(
  WidgetTester tester,
  _Turn turn, {
  bool disableAnimations = false,
  bool answered = false,
  bool looks = false,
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
    ..answerPost('/ready/', 'game/ready_talk')
    ..answerPost('/night-results/seen/', 'game/night_results_seen');
  final held = setup.http.hold(
    method: 'POST',
    path: '/onuw/games/${setup.gameId}/action/',
  );
  if (looks) {
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    await tester.pump();
  }
  if (turn.pick case final pick?) {
    await pressLikeAFinger(tester, find.text(pick).last);
    await tester.pump();
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    await tester.pump();
  }
  if (answered) {
    held.releaseAll();
    await setup.settle(tester);
  }
  final day = sheet.recordedMe(turn.talk);
  setup.answerMe(day);
  setup.ws
    ..addServerEvent(GameEvents.ownView(day))
    ..addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
  await setup.settle(tester);
  // The change ends, then the card is out and at rest.
  await tester.pump(const Duration(seconds: 3));
  await setup.settle(tester);
  await tester.pump(const Duration(milliseconds: 700));
}
