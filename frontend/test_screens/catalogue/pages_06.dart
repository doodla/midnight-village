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

/// Copies with nothing to do in window 1: a village role, one that wins
/// alone, and the longest role text.
const _becameAsleep = [
  RoleId.villager,
  RoleId.tanner,
  RoleId.minion,
  RoleId.werewolf,
  RoleId.mason,
];

/// Copies held once the night has told them all: a card seen, a card moved
/// (seen or not), a team.
const _becameTold = [
  RoleId.seer,
  RoleId.troublemaker,
  RoleId.robber,
  RoleId.drunk,
  RoleId.werewolf,
  RoleId.mason,
];
const _tooSoon =
    'the Doppelganger still looks: the night has told nobody yet who is with '
    'them, so nobody is asked';
const _asleep =
    'their card shows, or was looked at: nothing more to do tonight, the board '
    'waits for the day';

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
    '-not-yet': const _NoMain(_tooSoon, pumpNightNotYet),
    '-sleeper': pumpNightSleeper,
    '-sleeper-x1.6': const _AtText(1.6, pumpNightSleeper),
    '-sleeper-held': const _NoMain(_asleep, pumpNightSleeperHeld),
    '-sleeper-looked': const _NoMain(_asleep, pumpNightSleeperLooked),
    '-picked': pumpNightPicked,
    '-sending': _NoMain(
      _onItsWay,
      (tester) => pumpNightTapped(tester, Sent.onItsWay),
    ),
    '-not-sent': (tester) => pumpNightTapped(tester, Sent.lost),
    '-center-not-sent': (tester) =>
        pumpNightTapped(tester, Sent.lost, center: true),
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
    '-follow-up': (tester) => pumpBecame(tester, RoleId.seer),
    for (final role in _becameAsleep)
      '-became-${role.name}': _NoMain(
        _tooSoon,
        (tester) => pumpBecame(tester, role),
      ),
    '-became-drunk': (tester) => pumpBecame(tester, RoleId.drunk),
    for (final some in ['one', 'none'])
      '-became-minion-$some': _NoMain(
        _tooSoon,
        (tester) => pumpBecameMinion(tester, 'doppelganger-minion-$some'),
      ),
    '-became-werewolf-timed-out': _NoMain(
      _tooSoon,
      (tester) => pumpBecameTimedOut(tester, RoleId.werewolf),
    ),
    '-became-minion-10-long': _NoMain(
      _tooSoon,
      (tester) => pumpBecameTenLong(tester, RoleId.minion),
    ),
    for (final role in _becameTold)
      '-became-${role.name}-held': _NoMain(
        _asleep,
        (tester) => pumpBecameHeld(tester, role),
      ),
    '-became-minion-held-10-long': _NoMain(
      _asleep,
      (tester) => pumpBecameHeld(tester, RoleId.minion, long: true),
    ),
    '-chosen-seen': const _NoMain(_done, pumpNightChosenSeen),
    '-robber-chosen-seen': const _NoMain(_done, pumpNightRobberChosenSeen),
    '-lone-werewolf-held': (tester) =>
        pumpNightTeamHeld(tester, 'me_choose_prompt_werewolf_lone'),
    '-lone-werewolf-held-x1.6': _AtText(
      1.6,
      (tester) => pumpNightTeamHeld(tester, 'me_choose_prompt_werewolf_lone'),
    ),
    for (final (role, prompt) in _alone) ...{
      '-$role-held': _NoMain(
        _asleep,
        (tester) => pumpNightTeamHeld(tester, prompt, only: 0),
      ),
      '-$role-held-x1.6': _NoMain(
        _asleep,
        (tester) => pumpNightTeamHeld(tester, prompt, only: 0),
        scale: 1.6,
      ),
    },
    // The fullest card there is: three Werewolves with longer names.
    for (final (some, names, scale) in [
      ('ten-letters', tenLetterTeam, 1.0),
      ('ten-letters-x2', tenLetterTeam, 2.0),
      ('fourteen-letters', fourteenLetterTeam, 1.0),
    ])
      '-minion-held-three-$some': _NoMain(
        _asleep,
        (tester) => pumpNightTeamHeld(
          tester,
          'me_choose_prompt_minion',
          copied: true,
          names: names,
        ),
        scale: scale,
      ),
    '-minion-one-held': _NoMain(
      _asleep,
      (tester) => pumpNightTeamHeld(tester, 'me_choose_prompt_minion', only: 1),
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
      '-$role-held-10-long': _NoMain(
        _asleep,
        (tester) => pumpNightTeamHeld(tester, prompt, long: true),
      ),
      '-$role-held-three': _NoMain(
        _asleep,
        (tester) => pumpNightTeamHeld(tester, prompt, copied: true),
      ),
      '-$role-held-three-10-long': _NoMain(
        _asleep,
        (tester) => pumpNightTeamHeld(tester, prompt, copied: true, long: true),
      ),
      '-$role-held-three-x1.6': _NoMain(
        _asleep,
        (tester) => pumpNightTeamHeld(tester, prompt, copied: true),
        scale: 1.6,
      ),
      '-$role-held-three-10-long-x1.6': _NoMain(
        _asleep,
        (tester) => pumpNightTeamHeld(tester, prompt, copied: true, long: true),
        scale: 1.6,
      ),
    },
    '-3': pumpNightThree,
    '-4': pumpNightFour,
    '-9': pumpNightNine,
    '-10-long': pumpNightTenLong,
    '-10-long-x1.6': const _AtText(1.6, pumpNightTenLong),
    '-x1.3': const _AtText(1.3, pumpNightBoard),
    // The second turn at 0, a choice still owed.
    '-moment-left': pumpMomentLeft,
    '-moment-left-one-of-two': pumpMomentLeftOneOfTwo,
    '-moment-left-seer-one-center': pumpMomentLeftSeerCenter,
    '-moment-left-picked': pumpMomentLeftPicked,
    '-moment-left-sleeper': pumpMomentLeftSleeper,
    '-moment-left-10-long': pumpMomentLeftTenLong,
    '-moment-left-10-long-x2': const _AtText(2, pumpMomentLeftTenLong),
    '-card-counts': pumpCardCounts,
    '-cards-count-10-long': pumpCardsCountTenLong,
    '-cards-count-10-long-x2': const _AtText(2, pumpCardsCountTenLong),
  }),
];
