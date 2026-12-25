import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../test/helpers/extra_time.dart';
import '../test/helpers/finger.dart';
import '../test/helpers/sheet/sheet_data.dart' as sheet;
import '../test/helpers/shell_picks.dart';
import '../test/helpers/shell_setup.dart';
import '../test/helpers/table_setup.dart';

// The night's extra time: 06 at the second turn's 0 on phones that still owe
// a choice, and its length on 03.

/// 06 at 0 on the phone of [me], the cards of [picks] tapped.
Future<void> _atZero(
  WidgetTester tester,
  Map<String, dynamic> me, {
  List<String> picks = const [],
  bool counts = false,
}) async {
  final setup = await ShellSetup.pump(
    tester,
    me,
    learned: const {Cue.hold},
    clock: DateTime.parse(me['deadline'] as String),
    before: (s) =>
        counts ? takesPicks(s, me) : answerExtraTime(s, withExtraTime(me)),
  );
  await setup.settle(tester);
  for (final name in picks) {
    await pressLikeAFinger(
      tester,
      find.ancestor(of: find.text(name), matching: find.byType(FaceDownCard)),
    );
    await tester.pump();
  }
  if (counts) await setup.settle(tester);
}

/// 06 at 0, one card tapped that the server has: "This card counts."
Future<void> pumpCardCounts(WidgetTester tester) => _atZero(
  tester,
  sheet.recordedMe('me_choose_prompt_robber'),
  picks: [sheet.ana.name],
  counts: true,
);

/// 06 at 0 at ten with long names, both tapped: "These cards count."
Future<void> pumpCardsCountTenLong(WidgetTester tester) => _atZero(
  tester,
  sheet.tableOf(
    sheet.recordedMe('me_choose_prompt_troublemaker'),
    add: 5,
    rename: sheet.longNames,
  ),
  picks: [
    for (final seat in [sheet.ana, sheet.ben])
      sheet.longNames[seat.name] ?? seat.name,
  ],
  counts: true,
);

/// 06 at 0, nothing tapped: "Choose a card."
Future<void> pumpMomentLeft(WidgetTester tester) =>
    _atZero(tester, sheet.recordedMe('me_choose_prompt_seer'));

/// 06 at 0 on a phone with nothing to choose: "Who's with you?" stays.
Future<void> pumpMomentLeftSleeper(WidgetTester tester) =>
    _atZero(tester, sheet.recordedMe('me_choose_prompt_villager'));

/// 06 at 0 on the Troublemaker's phone, one of her two tapped.
Future<void> pumpMomentLeftOneOfTwo(WidgetTester tester) => _atZero(
  tester,
  sheet.recordedMe('me_choose_prompt_troublemaker'),
  picks: [sheet.ana.name],
);

/// 06 at 0 on the Seer's phone, one center card tapped that the server has:
/// one of two is no choice, so nothing says that it counts.
Future<void> pumpMomentLeftSeerCenter(WidgetTester tester) => _atZero(
  tester,
  sheet.recordedMe('me_choose_prompt_seer'),
  picks: [NightCopy.left],
  counts: true,
);

/// 06 at 0 on the Troublemaker's phone, both tapped and not sent.
Future<void> pumpMomentLeftPicked(WidgetTester tester) => _atZero(
  tester,
  sheet.recordedMe('me_choose_prompt_troublemaker'),
  picks: [sheet.ana.name, sheet.ben.name],
);

/// 06 at 0 at ten with long names, one of two tapped: the longest line over
/// the fullest board.
Future<void> pumpMomentLeftTenLong(WidgetTester tester) => _atZero(
  tester,
  sheet.tableOf(
    sheet.recordedMe('me_choose_prompt_troublemaker'),
    add: 5,
    rename: sheet.longNames,
  ),
  picks: [sheet.longNames[sheet.ana.name] ?? sheet.ana.name],
);

/// 03 on the host's own deck, at a server that has the length, scrolled so
/// the row and the ones around it are in sight.
Future<void> pumpDeckExtraTime(WidgetTester tester) async {
  final setup = await TableSetup.pump(
    tester,
    lobby: v2Lobby('detail_custom_deck'),
    viewer: 'Ana',
    timesOut: false,
  );
  await serveExtraTime(tester, setup);
  final edit = find.text(TableCopy.editDeck);
  await tester.ensureVisible(edit);
  await tester.pumpAndSettle();
  await pressLikeAFinger(tester, edit);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(DeckCopy.hostAway));
  await tester.pumpAndSettle();
}
