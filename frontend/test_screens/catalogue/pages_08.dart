part of '../screen_catalogue.dart';

/// Screen 08's states (one file per screen, so two screens' work never
/// meets in one file). In the gallery's order within the screen.
final _pages08 = <ScreenEntry>[
  ..._rebuilt('08-talk', null, {
    '-waiting': const _NoMain(_waits, pumpTalkWaiting),
    '-wait-failing': const _NoMain(_waits, pumpTalkWaitFailing),
    '-offline': pumpTalkOffline,
    '-results-seen-offline': pumpTalkResultsSeenOffline,
    '-10-long-offline': pumpTalkTenLongOffline,
    '-waiting-socket-down': const _NoMain(_waits, pumpTalkWaitingSocketDown),
  }),
  ..._rebuilt('08-talk', '08-talk.png', {
    '': pumpTalkSeer,
    '-drunk': pumpTalkDrunk,
    '-slept': pumpTalkSlept,
    '-held': pumpTalkHeld,
    '-held-doppelganger': pumpTalkDoppelgangerHeld,
    '-ready': pumpTalkReady,
    '-ready-focused': pumpTalkReadyFocused,
    '-sending': _NoMain(
      _onItsWay,
      (tester) => pumpTalkTapped(tester, Sent.onItsWay),
    ),
    '-not-sent': (WidgetTester tester) => pumpTalkTapped(tester, Sent.lost),
    '-10-long-not-sent': (WidgetTester tester) =>
        pumpTalkTapped(tester, Sent.lost, ten: true),
    '-taking-back': _NoMain(
      _onItsWay,
      (tester) => pumpTalkTapped(tester, Sent.onItsWay, back: true),
    ),
    '-taking-back-not-sent': (WidgetTester tester) =>
        pumpTalkTapped(tester, Sent.lost, back: true),
    '-3': pumpTalkThree,
    '-6-roles': pumpTalkSixRoles,
    '-8-roles': pumpTalkEightRoles,
    '-9': pumpTalkNine,
    '-10-long': pumpTalkTenLong,
    '-10-long-sounds': pumpTalkSounds,
    '-silenced': pumpTalkSilenced,
    '-ready-three-left': pumpTalkReadyThreeLeft,
    '-you-last': pumpTalkYouLast,
    '-nine-left': pumpTalkNineLeft,
    '-nine-left-x1.6': const _AtText(1.6, pumpTalkNineLeft),
    '-ready-three-left-x1.3': const _AtText(1.3, pumpTalkReadyThreeLeft),
    '-one-long-word': pumpTalkOneLongWord,
    '-all-ready': pumpTalkAllReady,
    '-all-ready-x1.6': const _AtText(1.6, pumpTalkAllReady),
    '-10-one-left': pumpTalkTenOneLeft,
    '-10-all-ready': pumpTalkTenAllReady,
    '-last-gone': pumpTalkLastGone,
    '-x1.3': const _AtText(1.3, pumpTalkSeer),
    // The night's own card over it, until it was read.
    '-card': pumpTalkCardRobber,
    '-card-x1.6': const _AtText(1.6, pumpTalkCardRobber),
    '-card-carried': pumpTalkCardCarried,
    '-card-carried-x1.6': const _AtText(1.6, pumpTalkCardCarried),
    '-card-still': pumpTalkCardRobberStill,
    '-card-drunk': pumpTalkCardDrunk,
    '-card-insomniac': pumpTalkCardInsomniac,
    '-card-minion': pumpTalkCardMinion,
    '-card-doppelganger-seer': pumpTalkCardDoppelgangerSeer,
    '-card-doppelganger-seer-x1.6': const _AtText(
      1.6,
      pumpTalkCardDoppelgangerSeer,
    ),
  }),
  // The night order's rail for decks of 0, 1, 5 and 9 roles that wake, at
  // rest and with My night held.
  ..._rebuilt('08-talk', '08-talk.png', {
    '-rail-0': (WidgetTester tester) => pumpTalkRail(tester, 0),
    for (final wakes in const [1, 5, 9]) ...{
      '-rail-$wakes': (WidgetTester tester) => pumpTalkRail(tester, wakes),
      '-rail-$wakes-held': (WidgetTester tester) =>
          pumpTalkRail(tester, wakes, held: true),
    },
  }),
  // My night held, every night's picture story (each a recorded talk:
  // story_samples.dart).
  ..._rebuilt('08-talk', '08-talk.png', {
    for (final night in [...allNights.keys, ...joinedNights.keys])
      '-held-$night': (WidgetTester tester) => pumpTalkStory(tester, night),
  }),
];
