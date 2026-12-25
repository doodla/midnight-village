import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/models/role.dart';

import '../contract/contract_shape.dart';
import 'night_record.dart';
import 'sheet_data.dart';
import 'story_samples.dart';

// The Doppelganger's nights by the role she copied, for "You" on the night
// board. What the night told her is always a recorded talk's own entries
// (story_samples.dart). Her board after a look is recorded for a copied Seer
// and Minion only, so the rest are a recorded board of hers with those
// entries and the prompt recorded for the copied role (or the recorded one
// with nothing to choose); each is checked against the contract's shape. Its
// `role_acting_as` stays the recorded one: the app does not read it.

/// Each copied role, to the recorded talk of a night she copied it and made
/// every choice she had.
final copiedNights = <RoleId, String>{
  for (final MapEntry(:key, value: me) in allNights.entries)
    if (NightRecord(me()) case NightRecord(
      isDoppelganger: true,
      copiedRole: final copied?,
      :final entries,
    ) when !entries.any((e) => e.info['nothing_chosen'] == true))
      RoleId.values.firstWhere((r) => r.name == copied.toLowerCase()): key,
};

/// Her nights no table recorded: a recorded copy of the role, with what the
/// role itself was recorded being told (or the first of the Werewolves her
/// copied Minion saw, for a table with one).
final joinedNights = <String, Map<String, dynamic> Function()>{
  'doppelganger-minion-one': () => _joined(RoleId.minion, (own) {
    final info = own['revealed_info'] as Map;
    info['teammate_names'] = [(info['teammate_names'] as List).first];
    return own;
  }),
  'doppelganger-minion-none': () =>
      _joined(RoleId.minion, (_) => _lastOf('minion-none')..['wave'] = 1),
  'doppelganger-insomniac-changed': () =>
      _joined(RoleId.insomniac, (_) => _lastOf('insomniac-changed')),
};

Map<String, dynamic> _lastOf(String night) =>
    (allNights[night]!()['night_results'] as List).last as Map<String, dynamic>;

Map<String, dynamic> _joined(
  RoleId role,
  Map<String, dynamic> Function(Map<String, dynamic> own) told,
) {
  final me = allNights[copiedNights[role]]!();
  final results = me['night_results'] as List;
  results.last = told(results.last as Map<String, dynamic>);
  checkHttpBody('GET', '/onuw/games/g/me/', 200, me);
  return me;
}

String copiedName(RoleId role) =>
    NightRecord(allNights[copiedNights[role]]!()).copiedName!;

/// What her turn as [role] showed her, null when nothing did.
NightResult? resultOf(RoleId role) {
  final report = NightReport.fromMe(allNights[copiedNights[role]]!());
  final followed = (report.windowOne! as CopiedResult).followUp;
  return switch (report.saw ?? followed) {
    SleptResult() || DidNothingResult() => null,
    final result => result,
  };
}

/// Her `/me/` with her look back and nothing after it yet, in [window].
Map<String, dynamic> afterLook(RoleId role, {int window = 1}) =>
    _board(role, window: window, entries: (all) => [all.first]);

/// Her `/me/` as her look's answer brings it: a copied Minion is told the
/// Werewolves with it; any other copy's result comes later.
Map<String, dynamic> lookAnswered(RoleId role) => role == RoleId.minion
    ? _board(role, window: 1, entries: (all) => all)
    : afterLook(role);

/// The same for a copied Minion told of one Werewolf, or of none.
Map<String, dynamic> minionAnswered(String night) => _board(
  RoleId.minion,
  window: 1,
  entries: (_) => joinedNights[night]!()['night_results'] as List,
);

/// Her `/me/` in window 2 with everything that night told her.
Map<String, dynamic> nightOver(RoleId role) =>
    _board(role, window: 2, entries: (all) => all);

/// Where the prompt of a copy that acts at once is recorded, by its role;
/// every other copy's is the Minion's: nothing to choose in window 1.
const _prompts = {
  RoleId.seer: 'me_choose_doppelganger_followup',
  RoleId.robber: 'me_choose_prompt_robber',
  RoleId.troublemaker: 'me_choose_prompt_troublemaker',
  RoleId.drunk: 'me_choose_prompt_drunk',
};

/// How her night went: she took every choice she had, passed on her new
/// role's, or never made her look (the server made it as window 1 closed).
enum HerTurn { acted, passed, lookTimedOut }

/// The copies that choose something in window 1.
final actsAtOnce = _prompts.keys.toSet();

/// What a night she copied [role] and played it as [turn] told her by [until]:
/// 1 and 2, that window open; 3, the talk. A pass and a time running out are
/// recorded for a Seer and for her Drunk, a look the server made for a
/// copied Villager.
List<Map<String, dynamic>> herEntries(
  RoleId role,
  HerTurn turn, {
  required int until,
}) {
  List<Map<String, dynamic>> told(String night) =>
      (allNights[night]!()['night_results'] as List)
          .cast<Map<String, dynamic>>();
  final all = told(copiedNights[role]!);
  final look = all.first;
  if (turn == HerTurn.lookTimedOut) {
    (look['revealed_info'] as Map)['nothing_chosen'] =
        (told('doppelganger-timed-out').first['revealed_info']
            as Map)['nothing_chosen'];
  }
  final passed = turn != HerTurn.acted && actsAtOnce.contains(role);
  return [
    look,
    if (passed && role == RoleId.drunk)
      told('doppelganger-drunk-timed-out').last
    else if (passed)
      told('seer-skipped').last..['wave'] = 1
    else
      for (final entry in all.skip(1))
        // The Insomniac's card is told as window 2 closes.
        if (until == 3 || entry['action_type'] != 'insomniac') entry,
  ];
}

/// Her `/me/` in window 2 of that night, and her talk after it.
Map<String, dynamic> herWindowTwo(RoleId role, HerTurn turn) =>
    _board(role, window: 2, entries: (_) => herEntries(role, turn, until: 2));

/// The same with a copied Werewolf who is alone: the one copy with a turn of
/// her own in window 2, asked what the lone Werewolf was recorded asked.
Map<String, dynamic> herLoneWindowTwo() {
  final me = herWindowTwo(RoleId.werewolf, HerTurn.acted);
  me['night_results'] = [(me['night_results'] as List).first];
  final asked =
      recordedMe('me_choose_prompt_werewolf_lone')['action_prompt'] as Map;
  final prompt = me['action_prompt'] as Map;
  for (final key in [
    'kind',
    'shapes',
    'role_acting_as',
    'chosen',
    'chooses_left',
  ]) {
    prompt[key] = asked[key];
  }
  checkHttpBody('GET', '/onuw/games/g/me/', 200, me);
  return me;
}

Map<String, dynamic> herTalk(RoleId role, HerTurn turn) {
  // The recorded talk of her board's own game.
  final me = allNights[copiedNights[RoleId.seer]]!()
    ..['night_results'] = herEntries(role, turn, until: 3);
  checkHttpBody('GET', '/onuw/games/g/me/', 200, me);
  return me;
}

Map<String, dynamic> _board(
  RoleId role, {
  required int window,
  required List<Object?> Function(List<Object?> all) entries,
}) {
  final talk = allNights[copiedNights[role]]!();
  final me = recordedMe(
    window == 1
        ? 'me_choose_doppelganger_followup'
        : 'me_window_2_doppelganger_acted',
  );
  me['night_results'] = entries(talk['night_results'] as List);
  final prompt = me['action_prompt'] as Map<String, dynamic>;
  if (window == 1) {
    final own =
        recordedMe(
              _prompts[role] ?? 'me_choose_doppelganger_minion_followup',
            )['action_prompt']
            as Map<String, dynamic>;
    prompt
      ..['kind'] = own['kind']
      ..['shapes'] = own['shapes']
      ..['role_acting_as'] = own['role_acting_as']
      ..['chooses_left'] = _prompts.containsKey(role) ? 1 : 0;
  }
  checkHttpBody('GET', '/onuw/games/g/me/', 200, me);
  return me;
}
