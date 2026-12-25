part of '../screen_catalogue.dart';

/// This phone's settings open over a screen (`SettingsLayer`): each kind of
/// board it stands on, the most rows (an Android phone's browser), and the
/// largest text; and the table's code it opens, at rest and once the table has
/// gone on.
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
  for (final (id, movesOn, scale) in [
    ('settings-code', false, 1.0),
    ('settings-code-x2', false, 2.0),
    ('settings-code-moving', true, 1.0),
    ('settings-code-moving-x2', true, 2.0),
  ])
    ..._rebuilt(id, null, {
      '': _NoMain(
        _sheet,
        (tester) => _codeShown(tester, movesOn: movesOn),
        scale: scale,
      ),
    }),
  // A name picked and not given, the vote's clock on the page.
  for (final (id, scale) in [
    ('settings-code-vote', 1.0),
    ('settings-code-vote-x2', 2.0),
  ])
    ..._rebuilt(id, null, {
      '': _NoMain(
        _sheet,
        (tester) => _codeShown(tester, over: pumpVotePicked),
        scale: scale,
      ),
    }),
  // At a waiting table: no stage, so no clock.
  ..._rebuilt('settings-code-table', null, {
    '': _NoMain(_sheet, (tester) async {
      await _openSettings(tester, pumpTableHost);
      await pressLikeAFinger(tester, find.text(SettingsCopy.showCode));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }),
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

Future<void> _codeShown(
  WidgetTester tester, {
  Future<ShellSetup> Function(WidgetTester tester) over = pumpNightBoard,
  bool movesOn = false,
}) async {
  late final ShellSetup setup;
  await _openSettings(tester, (t) async => setup = await over(t));
  await pressLikeAFinger(tester, find.text(SettingsCopy.showCode));
  await setup.settle(tester);
  if (!movesOn) return;
  setup
    ..answerMe(recordedMe('me_discussion_choose_seer'))
    ..resume();
  await setup.settle(tester);
  // The dawn under the page plays to its end.
  await tester.pump(Motion.dawn);
  await setup.settle(tester);
}

Future<void> _soundOn(WidgetTester tester, _Pump pump) async {
  addTearDown(Sounds.reset);
  await _openSettings(tester, pump);
  await pressLikeAFinger(tester, find.text(SpokenCopy.sound));
  await tester.pump(const Duration(milliseconds: 400));
}
