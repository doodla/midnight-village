part of '../screen_catalogue.dart';

/// Screen 04's states (one file per screen, so two screens' work never
/// meets in one file). In the gallery's order within the screen.
final _pages04 = <ScreenEntry>[
  // 04 to the end board, through the real shell (shell_fixtures.dart,
  // end_fixtures.dart).
  ..._rebuilt('04-your-card', '04-your-card.png', {
    '': pumpYourCard,
    '-held': const _NoMain(_held, pumpYourCardHeld),
    '-held-minion': const _NoMain(_held, pumpYourCardHeldMinion),
    '-held-doppelganger': _NoMain(
      _held,
      (tester) => pumpYourCardHeldAs(tester, 'Doppelganger'),
    ),
    // The Werewolf's three portraits, each held on the card.
    for (final wolf in WerewolfPortrait.values)
      '-held-werewolf-${wolf.name}': _NoMain(
        _held,
        (tester) =>
            _withWerewolf(wolf, () => pumpYourCardHeldAs(tester, 'Werewolf')),
      ),
    '-ready': const _NoMain(_done, pumpYourCardReady),
    '-ready-one-left': const _NoMain(_done, pumpYourCardReadyOneLeft),
    '-ready-one-left-x1.3': const _NoMain(
      _done,
      pumpYourCardReadyOneLeft,
      scale: 1.3,
    ),
    '-all-ready': const _NoMain(_done, pumpYourCardAllReady),
    '-ready-10-one-left-x1.6': const _NoMain(
      _done,
      pumpYourCardTenOneLeft,
      scale: 1.6,
    ),
    '-held-10-long': const _NoMain(_held, pumpYourCardHeldTenLong),
    '-ready-10-long': const _NoMain(_done, pumpYourCardTenLong),
    '-10-all-ready': const _NoMain(_done, pumpYourCardTenAllReady),
    '-ready-10-long-x1.6': const _NoMain(
      _done,
      pumpYourCardTenLong,
      scale: 1.6,
    ),
    '-x1.3': const _AtText(1.3, pumpYourCard),
    '-held-minion-x1.6': const _NoMain(
      _held,
      pumpYourCardHeldMinion,
      scale: 1.6,
    ),
  }),
  ..._rebuilt('04-your-card', null, {
    '-waiting': const _NoMain(_waits, pumpYourCardWaiting),
    '-wait-failing': const _NoMain(_waits, pumpYourCardWaitFailing),
    '-wait-failing-x1.6': const _NoMain(
      _waits,
      pumpYourCardWaitFailing,
      scale: 1.6,
    ),
    '-sending': _NoMain(
      _onItsWay,
      (tester) => pumpYourCardTapped(tester, Sent.onItsWay),
    ),
    '-not-sent': (WidgetTester tester) => pumpYourCardTapped(tester, Sent.lost),
    '-offline': pumpYourCardOffline,
  }),
];
