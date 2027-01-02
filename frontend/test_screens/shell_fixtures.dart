import '../test/helpers/finger.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/sounds.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/sound_board.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_choice.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/core/audio/fake_audio_backend.dart';
import '../test/helpers/component_sheet.dart' show holdDown;
import '../test/helpers/sheet/sheet_data.dart' as sheet;
import '../test/helpers/contract/contract_samples.dart';
import '../test/helpers/contract/server_json.dart' show withValues;
import '../test/helpers/shell_setup.dart';

// The rebuilt screens through the real shell (TableShell), as a phone of a
// recorded game has them: every answer is a recorded payload
// (contract_samples/), each state reached the way a player reaches it (a
// hold, taps, Choose) or the way the server moves on (a fetch, an event).
// Game 7 (five at the table, no Doppelganger): Ana the Seer is the phone.
// Game 8 (nine, with the Doppelganger): her phone, or the Drunk's.

/// The countdown drawn as at 14 s before [me]'s deadline, so a capture does
/// not depend on the clock.
DateTime? _fourteenBefore(Map<String, dynamic> me) => switch (me['deadline']) {
  final String deadline => DateTime.parse(
    deadline,
  ).subtract(const Duration(seconds: 14)),
  _ => null, // an untimed talk
};

/// Pumps the shell on the phone of [me] (with the board's cue learned or
/// not as in a first game: the hold learned on 04).
Future<ShellSetup> _shell(
  WidgetTester tester,
  Map<String, dynamic> me, {
  Set<Cue> learned = const {Cue.hold},
  double textScale = 1,
  bool holdMe = false,
}) async {
  final setup = await ShellSetup.pump(
    tester,
    me,
    learned: learned,
    clock: _fourteenBefore(me),
    textScale: textScale,
    holdMe: holdMe,
    // The talk acknowledges a night it shows open: answered as recorded.
    before: me['phase'] == 'discussion' ? _answerSeen : null,
  );
  await setup.settle(tester);
  return setup;
}

// ---------------------------------------------------------------------------
// 04 Your card
// ---------------------------------------------------------------------------

/// 04 as the deal lands, in a first game: the card face down with the hold
/// ring, "Ready" locked, nobody has looked.
Future<void> pumpYourCard(WidgetTester tester, {double textScale = 1}) =>
    _shell(
      tester,
      sheet.recordedMe('me_look_stage'),
      learned: const {},
      textScale: textScale,
    );

/// 04 held: the role card above the thumb; "Ready" has opened.
Future<void> pumpYourCardHeld(WidgetTester tester) async {
  await pumpYourCard(tester);
  await holdDown(tester, find.byType(FaceDownCard));
}

/// 04 held on the Minion's phone: the longest role text. Game 9's deal
/// (its deck holds the Minion), this phone dealt her (a value changed).
Future<void> pumpYourCardHeldMinion(WidgetTester tester) =>
    pumpYourCardHeldAs(tester, 'Minion');

/// 04 held on the phone of whoever was dealt [role] (game 9's deal, its deck
/// with that role in it and [without] another; values changed).
Future<void> pumpYourCardHeldAs(
  WidgetTester tester,
  String role, {
  String? without,
}) async {
  final me = sheet.recordedMe('me_auto_deck_9');
  (me['your_role'] as Map<String, dynamic>)['original_role'] = role;
  final deck = (me['roles_in_game'] as List).cast<Map<String, dynamic>>();
  me['roles_in_game'] = [
    for (final one in deck)
      if (one['role'] != without) one,
    if (!deck.any((one) => one['role'] == role)) {'role': role, 'count': 1},
  ];
  await _shell(tester, me, learned: const {});
  await holdDown(tester, find.byType(FaceDownCard));
}

/// 04 held at ten with long names, nobody ready: the card at its least,
/// the most tags under it, the Minion's words (the longest).
Future<void> pumpYourCardHeldTenLong(WidgetTester tester) async {
  final me = sheet.tenLong(sheet.recordedMe('me_look_stage'));
  (me['your_role'] as Map<String, dynamic>)['original_role'] = 'Minion';
  await _shell(tester, me, learned: const {});
  await holdDown(tester, find.byType(FaceDownCard));
}

/// 04 at ten with first and last names, everyone still to look.
Future<void> pumpYourCardTenFull(WidgetTester tester) =>
    _shell(tester, sheet.tenFull(sheet.recordedMe('me_look_stage')));

/// 04 after Ready, as `/me/` has it (a restart lands here too).
Future<void> pumpYourCardReady(WidgetTester tester) =>
    _shell(tester, sheet.recordedMe('me_look_ready'));

/// 04 after Ready with one left to look: Esme's tag alone.
Future<void> pumpYourCardReadyOneLeft(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(sheet.recordedMe('me_look_ready'), {sheet.esme.name}),
);

/// 04 after Ready with everyone ready, as the last `progress` says it
/// before the night: no tag left.
Future<void> pumpYourCardAllReady(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(sheet.recordedMe('me_look_ready'), const {}),
);

/// 04 after Ready at ten with long names, everyone ready, as the last
/// `progress` says it before the night: no tag left.
Future<void> pumpYourCardTenAllReady(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(sheet.tenLong(sheet.recordedMe('me_look_ready')), const {}),
);

/// 04 after Ready at ten with long names, one left to look.
Future<void> pumpYourCardTenOneLeft(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(sheet.tenLong(sheet.recordedMe('me_look_ready')), {'Gus'}),
);

/// 04 after Ready at ten with long names, Jo ready too: the most tags
/// raised, eight (with only you ready the tags are plain and the count says
/// it).
Future<void> pumpYourCardTenLong(WidgetTester tester, {double textScale = 1}) =>
    _shell(
      tester,
      sheet.doneOnly(sheet.tenLong(sheet.recordedMe('me_look_ready')), {
        sheet.tenNames[0].$1,
        sheet.tenNames[2].$1,
      }),
      textScale: textScale,
    );

// ---------------------------------------------------------------------------
// The night board
// ---------------------------------------------------------------------------

/// 05: a cold start in the night, while `/me/` loads.
Future<void> pumpNightLoading(WidgetTester tester) =>
    _shell(tester, sheet.recordedMe('me_choose_prompt_seer'), holdMe: true);

/// 06 as the window opens: nothing picked, the "You" ring (first board).
Future<ShellSetup> pumpNightBoard(
  WidgetTester tester, {
  double textScale = 1,
}) => _shell(
  tester,
  sheet.recordedMe('me_choose_prompt_seer'),
  textScale: textScale,
);

/// 06 on a phone with nothing to choose (Esme, the Villager): the village
/// sleeps, and is asked once to look at their own card.
Future<void> pumpNightSleeper(WidgetTester tester) =>
    _shell(tester, sheet.recordedMe('me_choose_prompt_villager'));

/// 06 on every other phone while the Doppelganger looks.
Future<void> pumpNightNotYet(WidgetTester tester) =>
    _shell(tester, sheet.recordedMe('me_choose_prompt_window1_sleeper'));

/// The same, their card held.
Future<void> pumpNightSleeperHeld(WidgetTester tester) async {
  await pumpNightSleeper(tester);
  await _holdYou(tester);
}

/// The same, once they have looked: "Nothing to do" in the button's place.
Future<void> pumpNightSleeperLooked(WidgetTester tester) async {
  await pumpNightSleeper(tester);
  final you = find.byType(OwnNightCard);
  if (you.evaluate().isEmpty) return;
  final finger = await holdDown(tester, you);
  await finger.up();
  await tester.pump();
  await tester.pump();
}

/// 06 with Cleo picked: "See Cleo".
Future<ShellSetup> pumpNightPicked(WidgetTester tester) async {
  final setup = await pumpNightBoard(tester);
  await pressLikeAFinger(tester, find.text(sheet.cleo.name).last);
  await tester.pump();
  return setup;
}

/// 06 on the Seer's phone with one center card picked: "Choose 1 more".
Future<void> pumpNightSeerCenter(WidgetTester tester) async {
  await pumpNightBoard(tester);
  await pressLikeAFinger(tester, find.text(NightCopy.left).last);
  await tester.pump();
}

/// 06 as the window opens on the phone of a recorded prompt (game 7 unless
/// the name says otherwise): the Robber, the Troublemaker, the lone Werewolf,
/// the Doppelganger's look.
Future<void> pumpNightAs(WidgetTester tester, String recordedPrompt) =>
    _shell(tester, sheet.recordedMe(recordedPrompt));

/// 06 on the Troublemaker's phone with two of the longest names the server
/// allows picked: "Swap {name}, {name}" wraps between words.
Future<void> pumpNightTroublemakerLong(WidgetTester tester) async {
  const long = ['Rosalind Fairweather', 'Bartholomew Longname'];
  await _shell(
    tester,
    sheet.tableOf(
      sheet.recordedMe('me_choose_prompt_troublemaker'),
      rename: {sheet.ana.name: long[0], sheet.ben.name: long[1]},
    ),
  );
  for (final name in long) {
    await pressLikeAFinger(tester, find.text(name).last);
    await tester.pump();
  }
}

/// 06 right after Choose: "Chosen", and what the choose's answer brought
/// open by itself (the Seer's look at Cleo; [robber]: the card she took).
Future<void> pumpNightChosen(WidgetTester tester, {bool robber = false}) async {
  final prompt = robber ? 'me_choose_prompt_robber' : 'me_choose_prompt_seer';
  final setup = await _shell(tester, sheet.recordedMe(prompt));
  setup.answerPost(
    '/action/',
    robber ? 'game/choose_submitted_robber' : 'game/choose_submitted_seer',
  );
  final target = robber ? sheet.ana.name : sheet.cleo.name;
  await pressLikeAFinger(tester, find.text(target).last);
  await tester.pump();
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
  await setup.settle(tester);
}

/// 06 right after the Robber's Choose: her new card open by itself.
Future<void> pumpNightRobberChosen(WidgetTester tester) =>
    pumpNightChosen(tester, robber: true);

/// 06 after the Robber's Choose, her result put away, then "You" held.
Future<void> pumpNightRobberChosenSeen(WidgetTester tester) =>
    pumpNightChosenSeen(tester, robber: true);

/// 06 after Choose, the result put away by a touch, then "You" held: the
/// result again, on its first page.
Future<void> pumpNightChosenSeen(
  WidgetTester tester, {
  bool robber = false,
}) async {
  await pumpNightChosen(tester, robber: robber);
  await pressAtLikeAFinger(tester, const Offset(8, 300));
  await tester.pump();
  await _holdYou(tester);
}

/// 06 on the phone of a role told its team when it woke (#341: a Werewolf
/// of a pack, the Minion, a Mason; game 8; the lone Werewolf, game 7), "You"
/// held: her role's card, the team in its picture, a named card each.
/// [long]: ten at the table, the team's names as long as the server allows, or
/// as [names] has them.
/// [only]: so many are told of (a value changed); 0: a lone Mason, a Minion
/// with no Werewolves. [copied]: a Doppelganger copied her way onto it: three
/// Werewolves or Masons in all, the most there can be.
Future<ShellSetup> pumpNightTeamHeld(
  WidgetTester tester,
  String recordedPrompt, {
  bool long = false,
  int? only,
  bool copied = false,
  Map<String, String>? names,
}) async {
  final me = sheet.recordedMe(recordedPrompt);
  final renamed = {if (long) ..._longTeam, ...?names};
  if (renamed.isNotEmpty) {
    sheet.tableOf(me, add: long ? 1 : 0, rename: renamed);
  }
  sheet.teamTold(
    me,
    (told) => [
      for (final name in (copied ? sheet.withDoppelganger(told) : told).take(
        only ?? told.length + 1,
      ))
        renamed[name] ?? name,
    ],
  );
  final setup = await _shell(tester, me);
  await _holdYou(tester);
  return setup;
}

/// Holds the board's "You" card down, when the board drew one: a board with
/// no own card is the sweep's own-card rule to name, not a setup error.
Future<void> _holdYou(WidgetTester tester) async {
  final you = find.ancestor(
    of: find.text(NightCopy.you),
    matching: find.byType(FaceDownCard),
  );
  if (you.evaluate().isEmpty) return;
  await holdDown(tester, you);
}

/// Game 8's team with names of ten letters, and of fourteen.
const tenLetterTeam = {
  'Ana': 'Maximilian',
  'Cleo': 'Clementine',
  'Ida': 'Bernadette',
};
const fourteenLetterTeam = {
  'Ana': 'Alexandra Wood',
  'Cleo': 'Theodora Black',
  'Ida': 'Bartholomew K.',
};

/// Game 8's long names, the team's at the server's 20 characters.
final _longTeam = {
  ...sheet.longNames,
  'Ana': 'Christopherina Woods',
  'Cleo': 'Philippa Ravenscroft',
  'Ida': 'Bartholomew Longname',
  'Fin': 'Wilhelmina Thornbury',
};

/// 06 at game 8's nine-seat table, on the Drunk's phone.
Future<void> pumpNightNine(WidgetTester tester) =>
    _shell(tester, sheet.recordedMe('me_choose_prompt_drunk'));

/// 06 at three: game 7 without Dev and Esme.
Future<void> pumpNightThree(WidgetTester tester) => _shell(
  tester,
  sheet.tableOf(
    sheet.recordedMe('me_choose_prompt_seer'),
    leave: {sheet.dev.name, sheet.esme.name},
  ),
);

/// 06 at four: game 7 without Esme: three others stand as a pair with the
/// third centred under them.
Future<void> pumpNightFour(WidgetTester tester) => _shell(
  tester,
  sheet.tableOf(
    sheet.recordedMe('me_choose_prompt_seer'),
    leave: {sheet.esme.name},
  ),
);

/// 06 at ten, as many as the server seats, with long names (game 8 and one
/// more seat).
Future<void> pumpNightTenLong(WidgetTester tester, {double textScale = 1}) =>
    _shell(
      tester,
      sheet.tableOf(
        sheet.recordedMe('me_choose_prompt_drunk'),
        add: 1,
        rename: sheet.longNames,
      ),
      textScale: textScale,
    );

// ---------------------------------------------------------------------------
// 08 Talk
// ---------------------------------------------------------------------------

/// What a phone has learned by its first talk: the hold (04) and the
/// board's wave.
const _firstTalk = {Cue.hold, Cue.nightChoose};

/// 08 as the night ends: My night sealed, nobody ready. Game 7, Ana the
/// Seer (held: "Cleo's card was: Werewolf.").
Future<ShellSetup> pumpTalkSeer(
  WidgetTester tester, {
  double textScale = 1,
  Set<Cue> learned = _firstTalk,
}) => _shell(
  tester,
  sheet.recordedMe('me_discussion_choose_seer'),
  learned: learned,
  textScale: textScale,
);

/// 08 on the Drunk's phone at game 8's nine-seat table, as the talk opens
/// (held: "You took Middle, unseen.").
Future<void> pumpTalkDrunk(WidgetTester tester) => _shell(
  tester,
  sheet.recordedMe('me_discussion_choose_drunk'),
  learned: Cue.values.toSet(),
);

/// 08 on a phone whose night told it nothing (Esme, a Villager): My night
/// says "You slept." when held.
Future<void> pumpTalkSlept(WidgetTester tester) => _shell(
  tester,
  sheet.recordedMe('me_discussion_choose_villager'),
  learned: Cue.values.toSet(),
);

/// 08 with My night held on the phone of [me] (a recorded talk `/me/`:
/// story_samples.dart): its night's picture story.
Future<void> pumpTalkHeldNight(
  WidgetTester tester,
  Map<String, dynamic> me,
) async {
  await _shell(tester, me, learned: Cue.values.toSet());
  await holdDown(tester, find.byType(SealedNote));
}

/// 08 with My night held: its story (Cleo's card).
Future<void> pumpTalkHeld(WidgetTester tester) async {
  await pumpTalkSeer(tester);
  await holdDown(tester, find.byType(SealedNote));
}

/// The talk's ack of the night's results.
void _answerSeen(ShellSetup setup) =>
    setup.answerPost('/night-results/seen/', 'game/night_results_seen');

/// 08 on the Doppelganger's phone (game 8), held a second time: window 1's
/// page, after the result.
Future<void> pumpTalkDoppelgangerHeld(WidgetTester tester) async {
  await _shell(
    tester,
    sheet.recordedMe('me_discussion_choose_doppelganger'),
    learned: _firstTalk,
  );
  final first = await holdDown(tester, find.byType(SealedNote));
  await first.up();
  await tester.pump();
  await holdDown(tester, find.byType(SealedNote));
}

/// 08 after "Ready to vote", as `/me/` has it: "Ready ✓", one of five
/// ready.
Future<void> pumpTalkReady(WidgetTester tester) =>
    _shell(tester, sheet.recordedMe('me_talk_ready'));

/// The same with the keyboard's focus on the pressed Ready.
Future<void> pumpTalkReadyFocused(WidgetTester tester) async {
  await pumpTalkReady(tester);
  Focus.of(
    tester.element(
      find.descendant(
        of: find.byType(PrimaryButton),
        matching: find.byType(InkWell),
      ),
    ),
  ).requestFocus();
  await tester.pump();
  await tester.pump();
  await tester.pump(Motion.quick);
}

/// 08 with everyone else ready to vote: only this phone's tag raised.
Future<void> pumpTalkYouLast(WidgetTester tester) => pumpTalkAt(
  tester,
  sheet.pendingOnly(sheet.recordedMe('me_discussion_choose_seer'), {
    sheet.ana.name,
  }),
);

/// 08 after "Ready to vote" with three still to ready.
Future<void> pumpTalkReadyThreeLeft(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), {
    sheet.ben.name,
    sheet.cleo.name,
    sheet.esme.name,
  }),
);

/// 08 after "Ready to vote" with everyone ready, as the last `progress`
/// says it before the vote opens: every tag flat and dim.
Future<void> pumpTalkAllReady(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), const {}),
);

/// 08 after "Ready to vote" while Esme's phone dropped past the grace
/// period: the server counts her out of `needed` and `pending` and names
/// her in `gone`, so her tag is torn and dark with "Left"; Dev still to go.
Future<void> pumpTalkLastGone(WidgetTester tester) =>
    _gone(tester, sheet.recordedMe('me_talk_ready'));

/// 08 at ten with long names after "Ready to vote", one left: Rosalind
/// Fairweather's tag bright with the hourglass.
Future<void> pumpTalkTenOneLeft(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(sheet.tenLong(sheet.recordedMe('me_talk_ready')), {
    'Rosalind Fairweather',
  }),
);

/// 08 at ten with long names after "Ready to vote", everyone ready, as the
/// last `progress` says it before the vote opens: every tag flat and dim.
Future<void> pumpTalkTenAllReady(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(sheet.tenLong(sheet.recordedMe('me_talk_ready')), const {}),
);

/// 08 after "Ready to vote" with one left whose name is a single word of
/// the server's 20 characters.
Future<void> pumpTalkOneLongWord(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(
    sheet.tableOf(
      sheet.recordedMe('me_talk_ready'),
      rename: {sheet.ben.name: _longWord},
    ),
    {_longWord, sheet.cleo.name},
  ),
);

/// A name of one word as long as the server allows.
const _longWord = 'Bartholomewfernandez';

/// 08 on a recorded talk [me], every cue learned.
Future<ShellSetup> pumpTalkAt(WidgetTester tester, Map<String, dynamic> me) =>
    _shell(tester, me, learned: Cue.values.toSet());

/// 08 at game 8's nine-seat table, on the Drunk's phone.
Future<void> pumpTalkNine(WidgetTester tester) =>
    pumpTalkAt(tester, sheet.recordedMe('me_discussion_choose_drunk'));

/// 08 at seven with eight roles, as the owner's table had.
Future<void> pumpTalkEightRoles(WidgetTester tester) =>
    pumpTalkAt(tester, sheet.recordedMe('me_discussion_choose_hunter'));

/// 08 with six roles as the mock has, their words the widest.
Future<void> pumpTalkSixRoles(WidgetTester tester) => pumpTalkAt(
  tester,
  sheet.recordedMe('me_discussion_choose_doppelganger_hunter'),
);

/// 08 at three: game 7 without Dev and Esme.
Future<void> pumpTalkThree(WidgetTester tester) => pumpTalkAt(
  tester,
  sheet.tableOf(
    sheet.recordedMe('me_discussion_choose_seer'),
    leave: {sheet.dev.name, sheet.esme.name},
  ),
);

/// 08 at ten with long names, the same ten as 04 and 09.
Future<void> pumpTalkTenLong(WidgetTester tester) => pumpTalkAt(
  tester,
  sheet.tenLong(sheet.recordedMe('me_discussion_choose_drunk')),
);

/// 08 at ten with long names, the soundboard open and its last sound on.
Future<void> pumpTalkSounds(WidgetTester tester) async {
  addTearDown(Sounds.reset);
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({});
  Sounds.reset();
  final backend = FakeAudioBackend();
  await Sounds.startWith(
    Sounds.catalogue,
    () => backend,
    watchLifecycle: false,
  );
  await pumpTalkTenLong(tester);
  await pressLikeAFinger(tester, find.byType(SoundHorn));
  await tester.pump();
  await pressLikeAFinger(tester, find.byType(SoundKey).last);
  await tester.pump();
  // Nothing left to put to sleep when the picture is taken down, whatever is
  // touched on it: the output is gone and opens no more.
  backend
    ..discard()
    ..everything = StateError('no output');
}

/// 08 where this phone's sound was turned off: no horn.
Future<void> pumpTalkSilenced(WidgetTester tester) async {
  addTearDown(Sounds.reset);
  Sounds.turn(on: false);
  await pumpTalkSeer(tester);
}

/// 08 at ten with long names, Jo ready: nine tags raised, this phone's
/// among them.
Future<void> pumpTalkNineLeft(WidgetTester tester) => pumpTalkAt(
  tester,
  sheet.doneOnly(
    sheet.tenLong(sheet.recordedMe('me_discussion_choose_drunk')),
    {sheet.tenNames[2].$1},
  ),
);

/// The night order's rail on 08 for a deck of [wakes] roles that wake: 0
/// (no rail: game 7's Villager, a deck of Villagers, the Hunter and the
/// Tanner), 1 (game 7's lone Werewolf, a deck of Werewolves and Villagers),
/// 5 (the Insomniac at seven whose card changed, as recorded) or 9 (game 8's Drunk at ten with long
/// names, every night role in the deck). [held]: My night held, the own
/// role marked.
Future<void> pumpTalkRail(
  WidgetTester tester,
  int wakes, {
  bool held = false,
}) async {
  final me = switch (wakes) {
    0 => sheet.withDeck(
      sheet.recordedMe('me_discussion_choose_villager'),
      const {RoleId.villager: 6, RoleId.hunter: 1, RoleId.tanner: 1},
    ),
    1 => sheet.withDeck(
      sheet.recordedMe('me_discussion_choose_werewolf_lone'),
      const {RoleId.werewolf: 2, RoleId.villager: 6},
    ),
    5 => sheet.recordedMe('me_discussion_choose_insomniac_changed'),
    _ => sheet.withDeck(
      sheet.tenLong(sheet.recordedMe('me_discussion_choose_drunk')),
      const {
        RoleId.doppelganger: 1,
        RoleId.werewolf: 2,
        RoleId.minion: 1,
        RoleId.mason: 2,
        RoleId.seer: 1,
        RoleId.robber: 1,
        RoleId.troublemaker: 1,
        RoleId.drunk: 1,
        RoleId.insomniac: 1,
        RoleId.villager: 2,
      },
    ),
  };
  if (held) return pumpTalkHeldNight(tester, me);
  await pumpTalkAt(tester, me);
}

// ---------------------------------------------------------------------------
// 09 Vote
// ---------------------------------------------------------------------------

/// 09 as the vote opens, in a first vote: nobody picked, the rows nudge
/// once. Game 7, Ana.
Future<ShellSetup> pumpVoteOpen(WidgetTester tester, {double textScale = 1}) =>
    _shell(
      tester,
      sheet.recordedMe('me_voting_unpicked'),
      learned: Cue.values.toSet().difference({Cue.voteLock}),
      textScale: textScale,
    );

/// 09 with Cleo picked: "Vote for Cleo", the one amber action.
Future<ShellSetup> pumpVotePicked(WidgetTester tester) async {
  final setup = await pumpVoteOpen(tester);
  setup.answerPost('/vote/', 'game/vote_repicked');
  await pressLikeAFinger(tester, voteRow(sheet.cleo.name));
  await setup.settle(tester);
  return setup;
}

/// 09 after "Vote for Cleo": her row red and sealed, the others as they
/// were; the plaque rests as a check and the count.
Future<void> pumpVoteLocked(WidgetTester tester) async {
  final setup = await pumpVotePicked(tester);
  setup.answerPost('/vote/', 'game/vote_locked');
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
  await setup.settle(tester);
}

/// 09 with No one picked, the last row: "Vote for no one".
Future<void> pumpVoteNoOnePicked(WidgetTester tester) async {
  final setup = await pumpVoteOpen(tester);
  setup.answerPost('/vote/', 'game/vote_picked_no_one');
  await pressLikeAFinger(tester, find.text(VoteCopy.noOne));
  await setup.settle(tester);
}

/// 09 with the vote given to no one (`/me/` says so): the No one row red and
/// sealed.
Future<void> pumpVoteNoOneGiven(WidgetTester tester) => _shell(
  tester,
  sheet.recordedMe('me_voting_no_one'),
  learned: Cue.values.toSet(),
);

/// 09 given to Cleo, then Ben tapped: Cleo's row still sealed, Ben's lifted,
/// "Change to Ben".
Future<void> pumpVoteChanging(WidgetTester tester) async {
  final setup = await _shell(
    tester,
    sheet.recordedMe('me_voting_locked'),
    learned: Cue.values.toSet(),
  );
  await pressLikeAFinger(tester, voteRow(sheet.ben.name));
  await setup.settle(tester);
}

/// 09 given to Cleo, then No one tapped: "Change to no one".
Future<void> pumpVoteChangingToNoOne(WidgetTester tester) async {
  final setup = await _shell(
    tester,
    sheet.recordedMe('me_voting_locked'),
    learned: Cue.values.toSet(),
  );
  await pressLikeAFinger(tester, find.text(VoteCopy.noOne));
  await setup.settle(tester);
}

/// 09 on a restart after a pick: `/me/`'s own `my_vote` (Cleo), not locked.
Future<void> pumpVoteRestartPicked(WidgetTester tester) => _shell(
  tester,
  sheet.recordedMe('me_voting_picked'),
  learned: Cue.values.toSet(),
);

/// 09 on a restart after the vote was given: `/me/` says locked.
Future<void> pumpVoteRestartLocked(WidgetTester tester) => _shell(
  tester,
  sheet.recordedMe('me_voting_locked'),
  learned: Cue.values.toSet(),
);

/// 09 at ten with long names.
Future<ShellSetup> pumpVoteTenLong(
  WidgetTester tester, {
  double textScale = 1,
}) => _shell(
  tester,
  sheet.tenLong(sheet.recordedMe('me_voting_unpicked')),
  learned: Cue.values.toSet(),
  textScale: textScale,
);

/// 09 at ten with long names, Gus's vote given: the hourglass on the other
/// rows; nine still to vote, this phone's player among them.
Future<void> pumpVoteNineLeft(WidgetTester tester) => _shell(
  tester,
  sheet.doneOnly(sheet.tenLong(sheet.recordedMe('me_voting_unpicked')), {
    'Gus',
  }),
  learned: Cue.values.toSet(),
);

/// 09 at ten with long names, Gus's and this phone's votes given: the
/// hourglass on the eight rows still to vote.
Future<void> pumpVoteNineLeftVoted(WidgetTester tester) => _shell(
  tester,
  sheet.doneOnly(sheet.tenLong(sheet.recordedMe('me_voting_locked')), {
    'Gus',
    sheet.tenNames[0].$1,
  }),
  learned: Cue.values.toSet(),
);

/// 09 given, with every vote in, as the last `progress` says it before the
/// end: no hourglass left.
Future<void> pumpVoteAllVoted(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(sheet.recordedMe('me_voting_locked'), const {}),
  learned: Cue.values.toSet(),
);

/// 09 at ten with long names, half the votes given, this phone's not yet:
/// the hourglass on the row of each player still to vote and on the plaque.
Future<void> pumpVoteTenHalfVoted(WidgetTester tester) => _shell(
  tester,
  sheet.doneOnly(sheet.tenLong(sheet.recordedMe('me_voting_unpicked')), {
    for (final i in const [1, 3, 4, 6, 8]) sheet.tenNames[i].$1,
  }),
  learned: Cue.values.toSet(),
);

/// 09 given at ten with long names, every vote in, as the last `progress`
/// says it before the end: no hourglass left.
Future<void> pumpVoteTenAllVoted(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(
    sheet.tenLong(sheet.recordedMe('me_voting_locked')),
    const {},
  ),
  learned: Cue.values.toSet(),
);

/// 09 given at ten with long names while Wolfgang's phone dropped past the
/// grace period mid-vote: his row ends in "Left", his name kept; Jo's and
/// Gus's in the hourglass.
Future<void> pumpVoteTenOneGone(WidgetTester tester) => _gone(
  tester,
  sheet.tenLong(sheet.recordedMe('me_voting_locked')),
  left: sheet.tenNames[7].$1,
  pending: {sheet.tenNames[2].$1, sheet.tenNames[9].$1},
  learned: Cue.values.toSet(),
);

/// 09 given at ten with long names, one left to vote.
Future<void> pumpVoteTenOneLeft(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(sheet.tenLong(sheet.recordedMe('me_voting_locked')), {
    'Gus',
  }),
  learned: Cue.values.toSet(),
);

/// 09 given while Esme's phone dropped past the grace period: her row torn
/// and grey, her name kept, Dev still to vote.
Future<void> pumpVoteLastGone(WidgetTester tester) => _gone(
  tester,
  sheet.recordedMe('me_voting_locked'),
  learned: Cue.values.toSet(),
);

/// [me] with [pending] still to go (Dev) and [left] gone (Esme), in the
/// order the server tells it: [left] still to go as the stage opens, then
/// the count past the grace that takes them out of it and names them gone.
Future<void> _gone(
  WidgetTester tester,
  Map<String, dynamic> me, {
  Set<Cue> learned = const {Cue.hold},
  String? left,
  Set<String>? pending,
}) async {
  final name = left ?? sheet.esme.name;
  final still = pending ?? {sheet.dev.name};
  sheet.pendingOnly(me, {...still, name});
  final players = (me['players'] as List).cast<Map<String, dynamic>>();
  final leaver = players.firstWhere((p) => p['display_name'] == name);
  final progress = me['progress'] as Map<String, dynamic>;
  final stage = me['phase'] == 'voting' ? 'vote' : 'talk';
  final setup = await _shell(tester, me, learned: learned);
  setup.ws.addServerEvent(
    withValues(ContractSamples.map('ws/game/progress_talk_gone'), {
      'stage': stage,
      'done': progress['done'],
      'needed': (progress['needed'] as int) - 1,
      'pending': [
        for (final p in players)
          if (still.contains(p['display_name'])) p['player_id'],
      ],
      'gone': [leaver['player_id']],
    }),
  );
  await setup.settle(tester);
}

/// 09 given to Cleo with one left to vote: the hourglass on Dev's row alone.
Future<void> pumpVoteLockedOneLeft(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(sheet.recordedMe('me_voting_locked'), {sheet.dev.name}),
  learned: Cue.values.toSet(),
);

/// 09 with everyone else's vote given: no hourglass, the plaque asks.
Future<void> pumpVoteYouLast(WidgetTester tester) => _shell(
  tester,
  sheet.pendingOnly(sheet.recordedMe('me_voting_unpicked'), {sheet.ana.name}),
  learned: Cue.values.toSet(),
);

/// 09 at a table with two practice players (Quin's phone): Scarecrow and
/// Teapot tagged "Practice", Pia not.
Future<void> pumpVotePractice(WidgetTester tester) => _shell(
  tester,
  sheet.recordedMe('me_voting_practice'),
  learned: Cue.values.toSet(),
);

/// 09 at three: game 7 without Dev and Esme.
Future<void> pumpVoteThree(WidgetTester tester) => _shell(
  tester,
  sheet.tableOf(
    sheet.recordedMe('me_voting_unpicked'),
    leave: {sheet.dev.name, sheet.esme.name},
  ),
  learned: Cue.values.toSet(),
);
// ---------------------------------------------------------------------------
// Waiting and failing: what a phone shows while a game's data is not here, or
// while the phone cannot reach the server (issue 10).
// ---------------------------------------------------------------------------

/// 08 while its `/me/` loads: the sky, the headline, the wait where the card
/// will be.
Future<void> pumpTalkWaiting(WidgetTester tester) => _shell(
  tester,
  sheet.recordedMe('me_discussion_choose_seer'),
  learned: Cue.values.toSet(),
  holdMe: true,
);

/// 09 while its `/me/` loads: the band, the headline, the wait where the
/// names will be.
Future<void> pumpVoteWaiting(WidgetTester tester) => _shell(
  tester,
  sheet.recordedMe('me_voting_unpicked'),
  learned: Cue.values.toSet(),
  holdMe: true,
);

/// 08 while its `/me/` cannot be read: the lantern out with "Try again", in
/// the talk's own frame.
Future<void> pumpTalkWaitFailing(WidgetTester tester) async {
  final setup = await ShellSetup.pump(
    tester,
    sheet.recordedMe('me_discussion_choose_seer'),
    learned: Cue.values.toSet(),
    before: (s) => s.failMe(),
  );
  await setup.settle(tester);
}

/// A game on screen when the phone loses the server: the screen's own
/// lantern let down, out, at the top in the middle, the seat and the screen
/// as they were (the socket down, the fetches failing).
Future<void> goOffline(WidgetTester tester, ShellSetup setup) async {
  setup.socket(connected: false);
  setup.failMe();
  setup.resume();
  await setup.settle(tester);
}

/// 06 with the phone offline.
Future<void> pumpNightOffline(WidgetTester tester) async {
  final setup = await _shell(tester, sheet.recordedMe('me_choose_prompt_seer'));
  await goOffline(tester, setup);
}

/// 08 with the phone offline.
Future<void> pumpTalkOffline(WidgetTester tester) async {
  final setup = await pumpTalkSeer(tester);
  await goOffline(tester, setup);
}

/// 09 with the phone offline.
Future<void> pumpVoteOffline(WidgetTester tester) async {
  final setup = await pumpVoteOpen(tester);
  await goOffline(tester, setup);
}

/// 04 with the phone offline, as the deal lands.
Future<void> pumpYourCardOffline(WidgetTester tester) async {
  final setup = await _shell(
    tester,
    sheet.recordedMe('me_look_stage'),
    learned: const {},
  );
  await goOffline(tester, setup);
}

Future<void> pumpNightTenLongOffline(WidgetTester tester) async {
  final setup = await _shell(
    tester,
    sheet.tableOf(
      sheet.recordedMe('me_choose_prompt_drunk'),
      add: 1,
      rename: sheet.longNames,
    ),
  );
  await goOffline(tester, setup);
}

Future<void> pumpTalkResultsSeenOffline(WidgetTester tester) async {
  final setup = await _shell(
    tester,
    sheet.recordedMe('me_talk_results_seen'),
    learned: Cue.values.toSet(),
  );
  await goOffline(tester, setup);
}

Future<void> pumpTalkTenLongOffline(WidgetTester tester) async {
  final setup = await _shell(
    tester,
    sheet.tenLong(sheet.recordedMe('me_discussion_choose_drunk')),
    learned: Cue.values.toSet(),
  );
  await goOffline(tester, setup);
}

Future<void> pumpVoteTenLongOffline(WidgetTester tester) async {
  final setup = await _shell(
    tester,
    sheet.tenLong(sheet.recordedMe('me_voting_unpicked')),
    learned: Cue.values.toSet(),
  );
  await goOffline(tester, setup);
}

/// 08's wait, its `/me/` not yet answered, with the game's socket down:
/// the wait's own lantern, lit, and no other.
Future<void> pumpTalkWaitingSocketDown(WidgetTester tester) async {
  final setup = await _shell(
    tester,
    sheet.recordedMe('me_discussion_choose_seer'),
    learned: Cue.values.toSet(),
    holdMe: true,
  );
  await goOffline(tester, setup);
}

/// 09's wait, its `/me/` not yet answered, with the game's socket down:
/// the wait's own lantern, lit, and no other.
Future<void> pumpVoteWaitingSocketDown(WidgetTester tester) async {
  final setup = await _shell(
    tester,
    sheet.recordedMe('me_voting_unpicked'),
    learned: Cue.values.toSet(),
    holdMe: true,
  );
  await goOffline(tester, setup);
}

/// 09 when a pick got no answer: "Not sent." with "Try again".
Future<void> pumpVoteNotSent(WidgetTester tester) async {
  final setup = await pumpVoteOpen(tester);
  setup.failPost('/vote/');
  await pressLikeAFinger(tester, voteRow(sheet.cleo.name));
  await setup.settle(tester);
}

/// [screen] on its own, in the app's theme (a frame no route reaches on
/// its own in a picture: the shell shows it only between two answers).
Future<void> _pumpFrame(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(
    ProviderScope(
      child: Consumer(
        builder: (context, ref, _) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ref.watch(appThemeProvider),
          builder: (context, child) =>
              GroundScope(ground: GroundKind.night, child: child!),
          home: screen,
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

void _noRetry() {}

/// 04 while its `/me/` loads (the deal has just landed): the village and
/// the headline, the wait where the card will be.
Future<void> pumpYourCardWaiting(WidgetTester tester) =>
    _pumpFrame(tester, const CardWait(failing: false, onRetry: _noRetry));

/// 04's wait while the game cannot be read: the lantern out, "Try again".
Future<void> pumpYourCardWaitFailing(WidgetTester tester) =>
    _pumpFrame(tester, const CardWait(failing: true, onRetry: _noRetry));

/// The wait of a game with no frame of its own to wait in.
Future<void> pumpGameWaiting(WidgetTester tester) =>
    _pumpFrame(tester, const GameWait(failing: false, onRetry: _noRetry));

/// The same while the game cannot be read (a night whose deal this phone
/// missed): the lantern out, "Try again".
Future<void> pumpGameWaitFailing(WidgetTester tester) =>
    _pumpFrame(tester, const GameWait(failing: true, onRetry: _noRetry));
