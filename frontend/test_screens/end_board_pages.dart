import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/primitives/death_mark.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sliced_art.dart';
import 'package:midnight_village/design_system/primitives/vote_tag.dart';
import 'package:midnight_village/design_system/primitives/you_seal.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart';

import '../test/helpers/end_board_pump.dart';
import '../test/helpers/end_board_rules.dart';
import '../test/helpers/outcome_samples.dart';
import '../test/helpers/screen_sweep.dart';
import 'screen_catalogue.dart';

// The end board (the end-of-game screen), static, for every outcome and player count: pages for `just
// screens` (strict at 360 and 390) and the pictures beside the mock. Each is
// the real `EndBoardView` on a recorded results body; the nine-player and
// ten-player tables are the recordings widened (`widened`), and the viewer is
// a seat (0 is the first). Each page is also a screen case: the sweep
// (test/screen_cases/) holds it to [endBoardSweep] at three phones and three
// text sizes, and presses its Play again like a finger.

/// The end board on [results], for the player in seat [viewer].
Future<void> pumpEndBoard(
  WidgetTester tester,
  Map<String, dynamic> results, {
  int viewer = 0,
  bool host = true,
  double textScale = 1,
  Size? screen,
  bool scrolled = false,
  bool top = false,
  EndAct? busy,
  bool hostLeft = false,
}) async {
  if (screen != null) {
    tester.view.physicalSize = screen * tester.view.devicePixelRatio;
  }
  await pumpEndBoardOn(
    tester,
    results,
    viewer: viewer,
    host: host,
    scale: textScale,
    busy: busy,
    hostLeft: hostLeft,
  );
  if (scrolled || top) {
    await tester.drag(
      find.byType(SingleChildScrollView),
      Offset(0, scrolled ? -10000 : 10000),
    );
    await tester.pump();
  }
}

/// The guest's page: Cleo, a Werewolf who lost to the village (the mock's
/// guest is one too).
const endGuestSeat = 2;

/// Dev, the guest whose mark is on in `results_marked` and `results_left`.
const endMarkedSeat = 3;

/// Ten players with long names, a tie (the mocks' 1d and 1e).
Map<String, dynamic> endTen() => widened(
  recordedResults('results_doppelganger'),
  add: 2,
  rename: longEndNames,
);

const _phone360x640 = Size(360, 640);

/// `results_left` with each player's `again` and `left` set by [set] (name to
/// (again, left)). Off the contract: the recording has one of each.
Map<String, dynamic> _leftWith(Map<String, (bool, bool)> set) =>
    offContractResults(
      'results_left',
      offContract: true,
      edit: (r) {
        for (final p in (r['players'] as List).cast<Map<String, dynamic>>()) {
          if (set[p['display_name']] case (final again, final left)) {
            p['again'] = again;
            p['left'] = left;
          }
        }
      },
    );

/// The pages, in the gallery's order.
final endBoardEntries = <ScreenEntry>[
  for (final (id, build) in <(String, Future<void> Function(WidgetTester))>[
    (
      '12-end-village-one-hanged',
      (t) => pumpEndBoard(t, recordedResults('results_moved_dead_card')),
    ),
    (
      '12-end-werewolves-nobody-hanged',
      (t) => pumpEndBoard(t, recordedResults('results_nobody_dies')),
    ),
    (
      '12-end-no-one-wins',
      (t) => pumpEndBoard(t, recordedResults('results_no_one_wins')),
    ),
    (
      '12-end-no-one-ties',
      (t) => pumpEndBoard(t, recordedResults('results_no_one_ties')),
    ),
    // Three votes on Dev, three for no one: the banner says why he hangs.
    ('12-end-no-one-ties-three', (t) => pumpEndBoard(t, threeAllWithNoOne())),
    ('12-end-tie', (t) => pumpEndBoard(t, recordedResults('results_tie'))),
    ('12-end-hunter', (t) => pumpEndBoard(t, recordedResults('results'))),
    (
      '12-end-tanner',
      (t) => pumpEndBoard(t, recordedResults('results_tanner_alone')),
    ),
    (
      '12-end-doppelganger',
      (t) =>
          pumpEndBoard(t, recordedResults('results_doppelganger'), viewer: 1),
    ),
    (
      '12-end-three-players',
      (t) =>
          pumpEndBoard(t, recordedResults('results_three_players'), viewer: 1),
    ),
    ('12-end-ten-top', (t) => pumpEndBoard(t, endTen(), top: true)),
    ('12-end-ten-end', (t) => pumpEndBoard(t, endTen(), scrolled: true)),
    (
      '12-end-guest',
      (t) => pumpEndBoard(
        t,
        recordedResults('results_five'),
        viewer: endGuestSeat,
        host: false,
      ),
    ),
    // The host's Leave on its way: busy on its scrap, Play again as it was
    // (the shell's own pages show Play again, "Not sent." and a refusal).
    (
      '12-end-leave-busy',
      (t) =>
          pumpEndBoard(t, recordedResults('results_five'), busy: EndAct.leave),
    ),
    // Dev (seat 3) wants another game: his Play again settles to the Go again
    // stamp, and his card wears it on every phone.
    (
      '12-end-guest-marked',
      (t) => pumpEndBoard(
        t,
        recordedResults('results_marked'),
        viewer: endMarkedSeat,
        host: false,
      ),
    ),
    // The host's phone: Dev marked, Fin gone from the table.
    (
      '12-end-marked-and-gone',
      (t) => pumpEndBoard(t, recordedResults('results_left')),
    ),
    // Cleo, alive, gone from the table: her stamp, with no ribbon.
    (
      '12-end-gone-alive',
      (t) => pumpEndBoard(t, _leftWith({'Cleo': (false, true)})),
    ),
    // Dev marked, then left: the gone stamp alone.
    (
      '12-end-gone-marked',
      (t) => pumpEndBoard(
        t,
        _leftWith({'Dev': (true, true), 'Fin': (false, false)}),
      ),
    ),
    (
      '12-end-all-marked-360x640',
      (t) => pumpEndBoard(
        t,
        _leftWith({
          for (final n in ['Ben', 'Cleo', 'Dev', 'Esme', 'Fin'])
            n: (true, false),
        }),
        screen: _phone360x640,
      ),
    ),
    (
      '12-end-ten-360x640',
      (t) => pumpEndBoard(t, endTen(), screen: _phone360x640),
    ),
    // Ana, the host, left: a guest's foot names nobody.
    (
      '12-end-guest-host-left',
      (t) => pumpEndBoard(
        t,
        _leftWith({'Ana': (false, true), 'Fin': (false, false)}),
        viewer: endGuestSeat,
        host: false,
        hostLeft: true,
      ),
    ),
    // The six-player Hunter game seen by the Hunter (his seal beside the slip).
    (
      '12-end-hunter-phone',
      (t) => pumpEndBoard(t, recordedResults('results'), viewer: 5),
    ),
    (
      '12-end-werewolves-win',
      (t) => pumpEndBoard(t, recordedResults('results_werewolves_win')),
    ),
    (
      '12-end-hunter-chain',
      (t) => pumpEndBoard(t, recordedResults('results_hunter_chain')),
    ),
    (
      '12-end-360x640',
      (t) => pumpEndBoard(
        t,
        recordedResults('results_moved_dead_card'),
        screen: _phone360x640,
      ),
    ),
  ])
    ScreenEntry(
      id,
      mock: null,
      build: build,
      playerScreen: true,
      sweep: switch (id) {
        '12-end-guest' || '12-end-guest-host-left' => endBoardGuestSweep,
        '12-end-guest-marked' => endBoardMarkedSweep,
        '12-end-leave-busy' => SweepPlan(
          main: const MainAction.none(
            'Leave is on its way: Play again waits for it',
          ),
          mustSee: endBoardSweep.mustSee,
          apart: endBoardSweep.apart,
          rules: endBoardSweep.rules,
          whenOpened: endBoardSweep.whenOpened,
        ),
        // Scrolled after it opens: the hanged need not be in view.
        '12-end-ten-end' || '12-end-ten-top' => endBoardScrolledSweep,
        _ => endBoardSweep,
      },
    ),
  // The phone's text at 1.6 (the gallery sets it on the phone).
  ScreenEntry(
    '12-end-text-1.6',
    mock: null,
    build: (t) => pumpEndBoard(t, recordedResults('results')),
    playerScreen: true,
    textScale: 1.6,
    sweep: endBoardSweep,
  ),
  // The same game at 1.6 for Esme, Fin's pick, after she marks.
  ScreenEntry(
    '12-end-marked-text-1.6',
    mock: null,
    build: (t) => pumpEndBoard(
      t,
      _leftWith({
        'Esme': (true, false),
        'Fin': (false, false),
        'Dev': (false, false),
      }),
      viewer: 4,
      host: false,
    ),
    playerScreen: true,
    textScale: 1.6,
    sweep: endBoardMarkedSweep,
  ),
  // A guest's marked Play again, Leave and who starts the next game at 1.6.
  ScreenEntry(
    '12-end-guest-marked-text-1.6',
    mock: null,
    build: (t) => pumpEndBoard(
      t,
      recordedResults('results_marked'),
      viewer: endMarkedSeat,
      host: false,
    ),
    playerScreen: true,
    textScale: 1.6,
    sweep: endBoardMarkedSweep,
  ),
];

final _onBoard = find.descendant(
  of: find.byType(EndBoardWindow),
  matching: find.byType(BoardCard),
);
final _foot = find.byType(EndFootBand);

/// What the end board is held to, beyond every screen's rules: no card lies
/// on another; no tag on a card or another tag; the Hunter's slip covers no
/// tag, seal or ribbon; the board's pieces are on the screen; the foot's
/// pieces lie apart, on the screen, each 48 to touch; the banner's words lie
/// inside the banner; the hanged are in the board's window when it opens (on
/// the mocks' phone; `end_board_test.dart` opens the plan on every phone
/// and text size).
/// The host's foot has Play again.
final endBoardSweep = SweepPlan(
  mustSee: [find.byType(EndBoardWindow), _foot],
  apart: [
    Apart.each('cards', _onBoard),
    Apart.each('tags', find.byType(VoteTag)),
    Apart.from('a tag on a card', find.byType(VoteTag), _onBoard),
    Apart.from(
      'the slip',
      find.descendant(
        of: find.byType(EndBoardWindow),
        matching: find.byType(PaperSlip),
      ),
      find.byWidgetPredicate(
        (w) => w is VoteTag || w is YouSeal || w is DeathRibbon,
      ),
    ),
    Apart.each('the foot', _footPieces),
  ],
  rules: [
    _boardOnScreen,
    _footToTouch,
    _bannerHoldsItsWords,
    _planKeepsTheRules,
  ],
  whenOpened: [_hangedInView, _planOpensByTheRule],
);

/// The board scrolled after it opens: every rule but the hanged in view.
final endBoardScrolledSweep = SweepPlan(
  main: endBoardSweep.main,
  mustSee: endBoardSweep.mustSee,
  apart: endBoardSweep.apart,
  rules: [
    _boardOnScreen,
    _footToTouch,
    _bannerHoldsItsWords,
    _planKeepsTheRules,
  ],
);

/// A guest's end board: who starts the next game, on a slip; a guest's Play
/// again is the amber button until they mark, then the Go again stamp.
final endBoardGuestSweep = SweepPlan(
  mustSee: endBoardSweep.mustSee,
  apart: endBoardSweep.apart,
  rules: endBoardSweep.rules,
  whenOpened: endBoardSweep.whenOpened,
);

/// A guest who marked: Play again is the Go again stamp, no amber.
final endBoardMarkedSweep = SweepPlan(
  main: const MainAction.none('marked: the host deals the next game'),
  mustSee: endBoardSweep.mustSee,
  apart: endBoardSweep.apart,
  rules: endBoardSweep.rules,
  whenOpened: endBoardSweep.whenOpened,
);

/// The foot's pieces: its cards, its scraps, Play again (a guest's, marked,
/// is a stamp), and a guest's slip that the host deals next.
final _footPieces = find.descendant(
  of: _foot,
  matching: find.byWidgetPredicate(
    (w) =>
        w is BoardCard ||
        w is PaperScrap ||
        w is PrimaryButton ||
        w is InkStamp ||
        w is PaperSlip,
  ),
);

List<String> _boardOnScreen(WidgetTester tester, Size screen) => [
  for (final r in paintedRects(
    find.byWidgetPredicate(
      (w) => w is VoteTag || w is YouSeal || w is DeathRibbon,
    ),
  ))
    if (r.left < -0.5 || r.right > screen.width + 0.5) 'off the screen: $r',
  for (final r in paintedRects(_onBoard))
    if (r.left < -0.5 || r.right > screen.width + 0.5) 'a card off: $r',
  for (final r in paintedRects(_footPieces))
    if (!onScreen(r, screen)) 'a piece of the foot off the screen: $r',
];

List<String> _footToTouch(WidgetTester tester, Size screen) => [
  for (final e in [
    ...find.byType(PaperScrap).evaluate(),
    ...find.byType(PrimaryButton).evaluate(),
  ])
    if ((e.renderObject! as RenderBox).size.height < 48)
      '${e.widget.runtimeType} under 48 to touch',
];

List<String> _bannerHoldsItsWords(WidgetTester tester, Size screen) {
  final banner = tester.getRect(find.byType(BannerSlice));
  return [
    for (final r in paintedRects(
      find.descendant(
        of: find.byType(BannerSlice),
        matching: find.byType(Text),
      ),
    ))
      if (r.left < -1 ||
          r.right > screen.width + 1 ||
          r.top < banner.top - 1 ||
          r.bottom > banner.bottom + 1)
        'the banner\'s words leave it: $r in $banner',
  ];
}

List<String> _hangedInView(WidgetTester tester, Size screen) {
  final window = tester.getRect(find.byType(EndBoardWindow));
  final seen = Rect.fromLTRB(
    window.left,
    window.top + EndMetrics.roof,
    window.right,
    window.bottom - EndMetrics.lip,
  ).inflate(1);
  return [
    for (final e in _onBoard.evaluate())
      if ((e.widget as BoardCard).semantics?.contains(EndCopy.hangedWord) ??
          false)
        if (paintedRect(e) case final r
            when !seen.contains(r.topLeft) || !seen.contains(r.bottomRight))
          '${(e.widget as BoardCard).name} (hanged) is not in view: $r',
  ];
}

/// The plan the board drew, on the real fonts, keeps the same rules as the
/// domain tests' stand-in measure (`end_board_rules.dart`): what hangs covers
/// nothing, and six or fewer gave up nothing they could give.
List<String> _planKeepsTheRules(WidgetTester tester, Size screen) {
  final plan = tester.widget<EndBoardWindow>(find.byType(EndBoardWindow)).plan;
  return [...coverFaults(plan), ..._failures(() => expectGaveUpNothing(plan))];
}

/// The board opens by the rule (`end_board_rules.dart`).
List<String> _planOpensByTheRule(WidgetTester tester, Size screen) {
  final plan = tester.widget<EndBoardWindow>(find.byType(EndBoardWindow)).plan;
  return _failures(() => expectOpensByTheRule(plan));
}

/// What a rule written as an `expect` says when it fails; empty when it holds.
List<String> _failures(void Function() rule) {
  try {
    rule();
    return const [];
  } on TestFailure catch (f) {
    return [(f.message ?? 'failed').replaceAll('\n', ' ')];
  }
}
