import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../test/helpers/component_sheet.dart' show holdDown;
import '../test/helpers/contract/contract_samples.dart';
import '../test/helpers/contract/server_json.dart';
import '../test/helpers/finger.dart';
import '../test/helpers/mock_http_client.dart';
import '../test/helpers/sheet/sheet_data.dart' as sheet;
import '../test/helpers/shell_setup.dart';
import 'shell_fixtures.dart';

// 04, 06, 08 and 09 between a tap and the server's answer: on its way (the
// button down under its own words) and lost ("Try again" over what it
// sends).

/// What becomes of the tap.
enum Sent { onItsWay, lost }

/// [setup]'s screen as its one button is pressed and the tap is [sent].
Future<void> _tap(
  WidgetTester tester,
  ShellSetup setup,
  String path,
  Sent sent,
) async {
  setup.failPost(path);
  if (sent == Sent.onItsWay) {
    setup.tapsStayOnTheirWay(tester);
    final answers = setup.http.hold(
      method: 'POST',
      path: '/onuw/games/${setup.gameId}$path',
    );
    addTearDown(answers.releaseAll);
  }
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
  await setup.settle(tester);
  await tester.pump(Motion.settle);
}

/// 04 after "Ready", the card seen; [ten]: at ten with long names.
Future<void> pumpYourCardTapped(
  WidgetTester tester,
  Sent sent, {
  bool ten = false,
}) async {
  final me = sheet.recordedMe('me_look_stage');
  final setup = await ShellSetup.pump(
    tester,
    ten ? sheet.tenLong(me) : me,
    learned: Cue.values.toSet(),
  );
  await setup.settle(tester);
  final hold = await holdDown(tester, find.byType(FaceDownCard));
  await hold.up();
  await tester.pump();
  await tester.pump(HoldToReveal.flip);
  await tester.pump(HoldToReveal.flip);
  await _tap(tester, setup, '/ready/', sent);
}

/// 06 after "See Cleo"; [center]: after "See Middle, Right".
Future<void> pumpNightTapped(
  WidgetTester tester,
  Sent sent, {
  bool center = false,
}) async {
  final setup = center
      ? await pumpNightBoard(tester)
      : await pumpNightPicked(tester);
  if (center) {
    for (final card in [NightCopy.middle, NightCopy.right]) {
      await pressLikeAFinger(tester, find.text(card).last);
      await setup.settle(tester);
    }
  }
  await _tap(tester, setup, '/action/', sent);
}

/// 08 after "Ready to vote"; [back]: after ready is taken back; [ten]: at ten
/// with long names.
Future<void> pumpTalkTapped(
  WidgetTester tester,
  Sent sent, {
  bool back = false,
  bool ten = false,
}) async {
  final me = sheet.recordedMe(
    back ? 'me_talk_ready' : 'me_discussion_choose_seer',
  );
  final setup = await pumpTalkAt(tester, ten ? sheet.tenLong(me) : me);
  await _tap(tester, setup, '/ready/', sent);
}

/// 09 after "Vote for {name}"; [ten]: at ten with long names, the longest
/// picked.
Future<void> pumpVoteTapped(
  WidgetTester tester,
  Sent sent, {
  bool ten = false,
}) async {
  final setup = ten
      ? await pumpVoteTenLong(tester)
      : await pumpVotePicked(tester);
  if (ten) {
    final longest = sheet.tenNames[6].$1;
    final players = sheet.tenLong(
      sheet.recordedMe('me_voting_unpicked'),
    )['players'];
    setup.http.answer(
      'POST',
      '/onuw/games/${setup.gameId}/vote/',
      withValues(ContractSamples.map('http/game/vote_repicked'), {
        'target_player_id': (players as List)
            .cast<Map<dynamic, dynamic>>()
            .firstWhere(
              (player) => player['display_name'] == longest,
            )['player_id'],
      }),
    );
    await pressLikeAFinger(tester, voteRow(longest));
    await setup.settle(tester);
  } else {
    // A poll finds the pick where the player left it.
    setup.answerMe(sheet.recordedMe('me_voting_picked'));
  }
  await _tap(tester, setup, '/vote/', sent);
}
