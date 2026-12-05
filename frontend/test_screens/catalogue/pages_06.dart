part of '../screen_catalogue.dart';

/// The roles told their team when they wake (#341), by their recorded
/// prompts: all three sleep through the window.
const _teams = [
  ('werewolf-pack', 'me_choose_prompt_werewolf_pack'),
  ('minion', 'me_choose_prompt_minion'),
  ('mason', 'me_choose_prompt_mason'),
];

/// The same roles told that nobody is with them: a lone Mason, a Minion with
/// no Werewolves.
const _alone = [
  ('lone-mason', 'me_choose_prompt_mason'),
  ('minion-none', 'me_choose_prompt_minion'),
];
const _asleep = 'nothing to do tonight: the board waits for the day';

/// Screen 06's states (one file per screen, so two screens' work never
/// meets in one file). In the gallery's order within the screen.
final _pages06 = <ScreenEntry>[
  // The Werewolf in a game, each of its three portraits (the gallery pins one
  // for every other picture, so a missing or wrong one would hide behind it).
  for (final wolf in WerewolfPortrait.values)
    ..._rebuilt('06-night-board', '06-night-action.png', {
      '-lone-werewolf-${wolf.name}': (tester) => _withWerewolf(
        wolf,
        () => pumpNightAs(tester, 'me_choose_prompt_werewolf_lone'),
      ),
    }),
  ..._rebuilt('06-night-board', null, {
    '-offline': pumpNightOffline,
    '-10-long-offline': pumpNightTenLongOffline,
  }),
  ..._rebuilt('06-night-board', '06-night-action.png', {
    '': pumpNightBoard,
    '-sleeper': const _NoMain(_asleep, pumpNightSleeper),
    '-picked': pumpNightPicked,
    '-seer-center': pumpNightSeerCenter,
    '-robber': (tester) => pumpNightAs(tester, 'me_choose_prompt_robber'),
    '-troublemaker': (tester) =>
        pumpNightAs(tester, 'me_choose_prompt_troublemaker'),
    '-troublemaker-long': pumpNightTroublemakerLong,
    '-lone-werewolf': (tester) =>
        pumpNightAs(tester, 'me_choose_prompt_werewolf_lone'),
    '-doppelganger': (tester) =>
        pumpNightAs(tester, 'me_choose_prompt_doppelganger_look'),
    '-chosen': const _NoMain(_done, pumpNightChosen),
    '-robber-chosen': const _NoMain(_done, pumpNightRobberChosen),
    '-follow-up': pumpNightFollowUp,
    '-chosen-seen': const _NoMain(_done, pumpNightChosenSeen),
    '-robber-chosen-seen': const _NoMain(_done, pumpNightRobberChosenSeen),
    '-robber-kept-at-dawn': const _KeptAtDawn(pumpNightRobberKeptAtDawn),
    '-robber-kept-at-dawn-x1.6': const _KeptAtDawn(
      pumpNightRobberKeptAtDawn,
      scale: 1.6,
    ),
    '-robber-kept-at-dawn-still': const _KeptAtDawn(
      pumpNightRobberKeptAtDawnStill,
    ),
    '-drunk-kept-at-dawn': const _KeptAtDawn(pumpNightDrunkKeptAtDawn),
    '-lone-werewolf-held': (tester) =>
        pumpNightTeamHeld(tester, 'me_choose_prompt_werewolf_lone'),
    for (final (role, prompt) in _alone)
      '-$role-held': _NoMain(
        _asleep,
        (tester) => pumpNightTeamHeld(tester, prompt, alone: true),
      ),
    for (final (role, prompt) in _teams) ...{
      '-$role-held': _NoMain(
        _asleep,
        (tester) => pumpNightTeamHeld(tester, prompt),
      ),
      '-$role-held-10-long-x2': _NoMain(
        _asleep,
        (tester) => pumpNightTeamHeld(tester, prompt, long: true),
        scale: 2.0,
      ),
    },
    '-3': pumpNightThree,
    '-4': pumpNightFour,
    '-9': pumpNightNine,
    '-10-long': pumpNightTenLong,
    '-10-long-x1.6': const _AtText(1.6, pumpNightTenLong),
    '-x1.3': const _AtText(1.3, pumpNightBoard),
  }),
];
