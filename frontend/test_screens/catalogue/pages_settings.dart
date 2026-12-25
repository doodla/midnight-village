part of '../screen_catalogue.dart';

/// This phone's settings open over a screen (`SettingsLayer`): each kind of
/// board it stands on, the most rows (an Android phone's browser), and the
/// largest text.
final _pagesSettings = <ScreenEntry>[
  for (final (id, pump, scale) in <(String, _Pump, double)>[
    ('01-join-settings', pumpJoinAndroidWeb, 1),
    ('01-door-settings', pumpAtTheDoor, 1),
    ('02-table-settings', pumpTableHost, 1),
    ('02-table-settings-x2', pumpTableHost, 2),
    ('02-table-settings-sound', pumpTableHost, 1),
    ('06-night-board-settings', (t) => pumpNightBoard(t), 1),
    ('06-night-board-settings-x2', (t) => pumpNightBoard(t), 2),
    ('08-talk-settings', pumpTalkSeer, 1),
    ('09-vote-settings', pumpVotePicked, 1),
    ('09-vote-settings-x2', pumpVotePicked, 2),
    ('12-end-settings', _pumpEndHost, 1),
    ('12-end-settings-x2', _pumpEndHost, 2),
  ])
    ..._rebuilt(id, null, {
      '': _NoMain(
        _sheet,
        (tester) => id.endsWith('-sound')
            ? _soundOn(tester, pump)
            : _openSettings(tester, pump),
        scale: scale,
        leavesAtTouch: true,
      ),
    }),
];

Future<void> _pumpEndHost(WidgetTester tester) =>
    pumpEndBoard(tester, recordedResults('results_moved_dead_card'));

Future<void> _openSettings(WidgetTester tester, _Pump pump) async {
  await pump(tester);
  await pressLikeAFinger(tester, find.byType(SettingsOpener));
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _soundOn(WidgetTester tester, _Pump pump) async {
  addTearDown(Sounds.reset);
  await _openSettings(tester, pump);
  await pressLikeAFinger(tester, find.text(SpokenCopy.sound));
  await tester.pump(const Duration(milliseconds: 400));
}
