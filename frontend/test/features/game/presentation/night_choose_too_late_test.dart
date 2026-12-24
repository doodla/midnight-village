// A choose that comes too late: the server stored none of it, and does for the
// player what the role must do. Once `/me/` has landed, the lifted cards and
// the button under the opened result are the server's, never the tap's.

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/sent_screens.dart';
import '../../../helpers/sheet/became_samples.dart';
import '../../../helpers/shell_setup.dart';

/// Every recorded 409 to a choose that stored nothing.
final _tooLate = [
  for (final sample in ContractSamples.index)
    if (sample.isHttp &&
        sample.status == 409 &&
        sample.path == '/onuw/games/{game_id}/action/' &&
        ContractSamples.map(sample.name)['code'] != 'already_chosen')
      sample.name.replaceFirst('http/', ''),
];

/// A lone Werewolf's talk, his turn passed over: his own recorded talk with
/// the entry recorded for one who looked at nothing.
Map<String, dynamic> _loneLookedAtNothing() =>
    recordedMe('me_discussion_choose_werewolf_lone')
      ..['night_results'] = recordedMe('me_talk_untimed')['night_results'];

typedef _Late = ({
  String name,
  Map<String, dynamic> Function() night,
  String pick,
  Map<String, dynamic> Function() after,
  List<String> took,
});

final _late = <_Late>[
  (
    name: 'the Drunk: another card is taken for them',
    night: () => recordedMe('me_choose_prompt_drunk'),
    pick: NightCopy.right,
    after: () => recordedMe('me_discussion_choose_drunk'),
    took: [NightCopy.middle],
  ),
  (
    name: 'the Drunk: the very card is taken',
    night: () => recordedMe('me_choose_prompt_drunk'),
    pick: NightCopy.middle,
    after: () => recordedMe('me_discussion_choose_drunk'),
    took: [NightCopy.middle],
  ),
  (
    name: 'a lone Werewolf: he looked at nothing',
    night: () => recordedMe('me_choose_prompt_werewolf_lone'),
    pick: NightCopy.left,
    after: _loneLookedAtNothing,
    took: [],
  ),
  (
    name: "the Doppelganger's look: another player is copied for her",
    night: () => recordedMe('me_choose_prompt_doppelganger_look'),
    pick: 'Cleo',
    after: () => herTalk(RoleId.villager, HerTurn.lookTimedOut),
    took: [copiedName(RoleId.villager)],
  ),
  (
    name: "the Doppelganger's Drunk: another card is taken for her",
    night: () => afterLook(RoleId.drunk),
    pick: NightCopy.left,
    after: () => herTalk(RoleId.drunk, HerTurn.passed),
    took: [NightCopy.right],
  ),
];

/// The cards lifted on the board, by their names.
List<String> _lifted(WidgetTester tester) => [
  for (final card in tester.widgetList<FaceDownCard>(
    find.descendant(
      of: find.byType(NightBoard),
      matching: find.byType(FaceDownCard),
    ),
  ))
    if (card.selected) card.caption ?? card.ownerName ?? NightCopy.you,
  for (final card in tester.widgetList<OwnNightCard>(find.byType(OwnNightCard)))
    if (card.selected) NightCopy.you,
];

void main() {
  test('a choose has a 409 recorded that stored nothing', () {
    expect(_tooLate, isNotEmpty);
  });

  for (final refusal in _tooLate) {
    for (final late in _late) {
      for (final viewFirst in [false, true]) {
        testWidgets('${late.name} ($refusal, '
            '${viewFirst ? '/me/ first' : 'the answer first'})', (
          tester,
        ) async {
          final s = await ShellSetup.pump(
            tester,
            late.night(),
            learned: Cue.values.toSet(),
          );
          await s.settle(tester);
          s
            ..answerNightResultsSeen()
            ..answerPost('/action/', refusal, status: 409);
          final game = '/onuw/games/${s.gameId}';
          final answer = s.http.hold(method: 'POST', path: '$game/action/');
          final me = s.http.hold(method: 'GET', path: '$game/me/');

          await pressLikeAFinger(tester, find.text(late.pick).last);
          await tester.pump();
          await pressLikeAFinger(tester, sentButton.last);
          await tester.pump();
          final after = late.after();
          s.answerMe(after);
          if (viewFirst) {
            s.ws.addServerEvent(GameEvents.ownView(after));
          } else {
            answer.releaseAll();
            await s.settle(tester);
            expect(_lifted(tester), [late.pick], reason: 'not known yet');
            expect(buttonSays(NightCopy.chosen), isFalse);
            expect(downOf(tester), 1, reason: 'held');
          }
          s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
          await s.settle(tester);
          answer.releaseAll();
          me.releaseAll();
          s.http.stopHolding(method: 'GET', path: '$game/me/');
          await s.settle(tester);

          expect(find.byType(HeldFace), findsOneWidget, reason: 'it opens');
          expect(_lifted(tester), late.took, reason: 'what the server did');
          // His turn is over either way: nothing asks him to choose again.
          expect(plaqueOf(tester).phase, ButtonPhase.done);
          expect(
            plaqueOf(tester).label,
            late.took.isEmpty ? NightCopy.nothingToDo : NightCopy.chosen,
          );

          await pressAtLikeAFinger(tester, const Offset(10, 300));
          await s.settle(tester);
          await tester.pump(const Duration(seconds: 3));
          await s.settle(tester);
          expect(find.byType(TalkScreen), findsOneWidget);
          await s.close(tester);
        });
      }
    }
  }
}
