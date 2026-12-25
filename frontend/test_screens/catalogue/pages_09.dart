part of '../screen_catalogue.dart';

/// Screen 09's states (one file per screen, so two screens' work never
/// meets in one file). In the gallery's order within the screen.
final _pages09 = <ScreenEntry>[
  ..._rebuilt('09-vote', null, {
    '-waiting': const _NoMain(_waits, pumpVoteWaiting),
    '-not-sent': pumpVoteNotSent,
    '-sending': _NoMain(
      _onItsWay,
      (tester) => pumpVoteTapped(tester, Sent.onItsWay),
    ),
    '-vote-not-sent': (tester) => pumpVoteTapped(tester, Sent.lost),
    '-10-long-vote-not-sent': (tester) =>
        pumpVoteTapped(tester, Sent.lost, ten: true),
    '-offline': const _NoMain(_waits, pumpVoteOffline),
    '-10-long-offline': const _NoMain(_waits, pumpVoteTenLongOffline),
    '-waiting-socket-down': const _NoMain(_waits, pumpVoteWaitingSocketDown),
  }),
  ..._rebuilt('09-vote', '09-vote.png', {
    // "Pick a name" is the locked plaque: pressed, it nudges the slips.
    '': (tester) => pumpVoteOpen(tester),
    '-picked': pumpVotePicked,
    '-locked': const _NoMain(_done, pumpVoteLocked),
    '-no-one-picked': pumpVoteNoOnePicked,
    '-no-one-given': const _NoMain(_done, pumpVoteNoOneGiven),
    '-changing': pumpVoteChanging,
    '-changing-to-no-one': pumpVoteChangingToNoOne,
    '-restart-picked': pumpVoteRestartPicked,
    '-restart-locked': const _NoMain(_done, pumpVoteRestartLocked),
    '-3': pumpVoteThree,
    '-10-long': (tester) => pumpVoteTenLong(tester),
    '-10-long-first': (tester) => pumpVoteTenLong(tester, learned: {}),
    '-10-long-x1.6': const _AtText(1.6, pumpVoteTenLong),
    '-practice': pumpVotePractice,
    '-locked-one-left': const _NoMain(_done, pumpVoteLockedOneLeft),
    '-you-last': pumpVoteYouLast,
    '-nine-left': pumpVoteNineLeft,
    '-nine-left-voted': const _NoMain(_done, pumpVoteNineLeftVoted),
    '-nine-left-x1.6': const _AtText(1.6, pumpVoteNineLeft),
    '-you-last-x1.3': const _AtText(1.3, pumpVoteYouLast),
    '-all-voted': const _NoMain(_done, pumpVoteAllVoted),
    '-last-gone': const _NoMain(_done, pumpVoteLastGone),
    '-10-half-voted': pumpVoteTenHalfVoted,
    '-10-one-gone': const _NoMain(_done, pumpVoteTenOneGone),
    '-10-all-voted': const _NoMain(_done, pumpVoteTenAllVoted),
    '-10-one-left-x1.6': const _NoMain(_done, pumpVoteTenOneLeft, scale: 1.6),
    '-x1.3': const _AtText(1.3, pumpVoteOpen),
  }),
];
