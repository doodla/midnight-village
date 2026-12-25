// The screen sweep over the gallery's catalogue: every screen state that
// `just screens` draws (test_screens/screen_catalogue.dart) is pumped once and
// held to the sweep's rules (test/helpers/screen_sweep.dart) at three phones
// and three text sizes, its main action pressed by a finger. A state is
// declared once, in the catalogue; this file derives its test from it. The
// states that do not hold yet are listed in not_yet_swept.dart, each with what
// fails, and are not run here: that list is a to-do that only shrinks
// (screen_registry_test.dart).
//
// Each state is also watched at rest (still_screen.dart): it asks for no
// frames but its clock's, its field's cursor and its ambient motion, and a
// clock tick redraws the clock alone.
//
// What only the sweep saw on GitHub: a press that did not reach the main button
// on three night states (#597); the late friend's "Try again" without a lantern,
// and a page still redrawing (#567); an end board line a screen reader could not
// press (#519); a held card's face off the bottom at 360x640 (#145). Before one
// of its rules, phones or text sizes is cut, show what else sees these.
//
// The catalogue is swept in [sweepShards] parts, one test file each
// (`sweep_1of6_test.dart` ...), so `flutter test` runs them side by side.
// sweep_all.dart is the whole sweep in one file, for a deliberate break to
// run one named state wherever the parts put it.
import 'package:flutter_test/flutter_test.dart';

import '../../test_screens/screen_catalogue.dart';
import '../helpers/amber_rule.dart';
import '../helpers/cut_title_rules.dart';
import '../helpers/fit_checks.dart';
import '../helpers/night_board_rules.dart';
import '../helpers/same_for_every_role.dart';
import '../helpers/screen_sweep.dart';
import '../helpers/stage_clock.dart';
import '../helpers/still_screen.dart';
import 'not_yet_swept.dart';

/// How many parts the sweep runs in.
const sweepShards = 6;

/// `--dart-define=SWEEP_ALL=true` sweeps the states in the to-do list too,
/// and prints what fails, one line each, for the list.
const _all = bool.fromEnvironment('SWEEP_ALL');

/// The catalogue's states the sweep holds: every screen built, but the
/// component sheet's pages (fit_sweep_test.dart sweeps those, every page at
/// every width and text size) and a page that is a state drawn at a larger
/// text size (the sweep turns its twin through every text size).
List<ScreenEntry> sweptEntries() => [
  for (final entry in screenCatalogue)
    if (entry.build != null &&
        !entry.id.startsWith('c-') &&
        entry.textScale == 1)
      entry,
];

/// A night board state (screen 06) draws the player's own card, for the
/// own card's rules to hold, at every phone and text size.
ScreenRule _ownCardDrawn(String id) =>
    (tester, screen) => [
      if (id.startsWith('06-') && ownCard.evaluate().isEmpty)
        '$id is a night board and draws no own card (OwnNightCard.boardKey)',
    ];

/// The catalogue's night board states (screen 06), each at its own text
/// size: a finger holds the own card on each (`ownCardProblems`), on a
/// fresh pump at every phone size. A board kept past its turn leaves at the
/// first touch (`ScreenEntry.leavesAtTouch`): it has no own card to hold after.
List<ScreenEntry> touchedEntries() => [
  for (final entry in screenCatalogue)
    if (entry.build != null &&
        entry.id.startsWith('06-') &&
        !entry.leavesAtTouch)
      entry,
];

/// The `main` of part [shard] (1 to [parts]); one part is the whole sweep
/// (sweep_all.dart).
void runSweep(int shard, {int parts = sweepShards}) {
  final entries = sweptEntries();
  for (var i = shard - 1; i < entries.length; i += parts) {
    final entry = entries[i];
    final notYet = notYetSwept[entry.id];
    if (notYet != null && !_all) continue;
    testWidgets(entry.id, (tester) async {
      final plan = entry.sweep;
      final problems = await sweepScreen(
        tester,
        entry.build!,
        // Every state: a stage the server times shows its clock
        // (stage_clock.dart); a night board's labels lie on no card or name
        // (night_board_rules.dart); the cut title is whole, lies under
        // nothing and keeps its size (cut_title_rules.dart); no word is
        // broken across two lines (fit_checks.dart); one amber plaque and
        // no other amber (amber_rule.dart); a night board draws one own
        // card, face down at rest (same_for_every_role.dart).
        SweepPlan(
          main: plan.main,
          mustSee: plan.mustSee,
          apart: plan.apart,
          rules: [
            ...plan.rules,
            stageClockProblems,
            nightBoardProblems,
            cutTitleProblems,
            brokenWordProblems,
            amberProblems,
            _ownCardDrawn(entry.id),
            ownCardAtRestProblems,
          ],
          whenOpened: plan.whenOpened,
        ),
        settleFrames: entry.frames ?? 10,
      );
      if (_all) {
        // ignore: avoid_print
        print(
          'SWEPT ${entry.id} | ${problems.isEmpty ? 'ok' : problems.join(' || ')}',
        );
        return;
      }
      expect(
        problems,
        isEmpty,
        reason:
            '${entry.id} breaks the screen rules above. Fix the screen; a '
            'state that cannot be fixed in this change is not hidden by '
            'loosening a rule for everything.',
      );
    });
    if (restNotYet.containsKey(entry.id) && !_all) continue;
    testWidgets('${entry.id} at rest', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = sweepSizes.last;
      addTearDown(tester.view.reset);
      await entry.build!(tester);
      for (var i = 0; i < (entry.frames ?? 10); i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final rest = await watchAtRest(tester);
      final problems = [...rest.problems, ...await clockTickProblems(tester)];
      if (_all) {
        // ignore: avoid_print
        print(
          'REST ${entry.id} | ${rest.frames} frames | '
          '${problems.isEmpty ? 'ok' : problems.join(' || ')}',
        );
        return;
      }
      expect(
        problems,
        isEmpty,
        reason:
            '${entry.id} keeps drawing while nothing happens, or its clock '
            'redraws more than itself (test/helpers/still_screen.dart). Make '
            'the source still, or move it into a source on the allowed list.',
      );
    });
  }
  final touched = touchedEntries();
  for (var i = shard - 1; i < touched.length; i += parts) {
    final entry = touched[i];
    if (notYetSwept.containsKey(entry.id) && !_all) continue;
    // Held, the own card shows the board's face; let go, it hides it; an
    // opened result goes at the first touch (same_for_every_role.dart). On
    // every phone, each opened fresh at its size: a hold is a finger on
    // glass, and a small phone's is the one a builder does not try.
    for (final size in sweepSizes) {
      testWidgets('${entry.id} held ${sizeLabel(size)}', (tester) async {
        final problems = await touchScreen(
          tester,
          entry.build!,
          ownCardProblems,
          size: size,
          textScale: entry.textScale,
          settleFrames: entry.frames ?? 10,
        );
        expect(
          problems,
          isEmpty,
          reason:
              '${entry.id}: the own card under a finger, on '
              '${sizeLabel(size)} at text x${entry.textScale}',
        );
      });
    }
  }
}
