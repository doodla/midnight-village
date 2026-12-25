// Every state the screen sweep holds (sweptEntries(), from the catalogue) is
// held to the settled rules (test/helpers/settled_parts.dart) at every phone
// in `sweepSizes`: it opens with nothing already drawn pushed by what arrives
// later, its landmarks (the scene's picture, the cut title) stay where they
// were first drawn across the swap from one screen to the next, and a finger
// down presses and moves only the part under it.
//
// What only this check saw on GitHub: seals that took a tap and showed no press
// (#409); "Scan to join" and "Code" jumping 19 px (#536); a line that showed no
// press (#519); the end board jumping on its second frame (#441, after #215).
// Before one of its rules or phones is cut, show what else sees these.
//
// The states and phones are dealt over [settledParts] parts, one test file
// each (`settled_1of4_test.dart` ...), so they run side by side.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_screens/screen_catalogue.dart';

import '../helpers/screen_sweep.dart';
import '../helpers/settled_parts.dart';
import 'settled_not_yet.dart';
import 'settled_widened_not_yet.dart';
import 'sweep_run.dart';

/// `--dart-define=SWEEP_ALL=true` prints every state's problems, one line
/// each, and fails none.
const _all = bool.fromEnvironment('SWEEP_ALL');

/// How many parts the settled check runs in.
const settledParts = 4;

/// The `main` of part [part] (1 to [settledParts]): every [settledParts]th
/// test, counted over all of them.
void runSettled(int part) {
  var dealt = 0;
  bool mine() => dealt++ % settledParts == part - 1;
  for (final entry in sweptEntries()) {
    final notYet = settledNotYet.keys.any(entry.id.startsWith);
    if (notYet && !_all) continue;
    for (final size in sweepSizes) {
      if (settledWidenedWaits(entry.id, sizeLabel(size)) && !_all) continue;
      if (!mine()) continue;
      testWidgets('${entry.id} opens in place and a touch moves only its '
          'part, at ${sizeLabel(size)}', (tester) async {
        final problems = await _problemsOf(tester, entry, size);
        if (_all) {
          // ignore: avoid_print
          print('SETTLED ${entry.id} | ${problems.join(' || ')}');
          return;
        }
        expect(
          problems,
          isEmpty,
          reason:
              'frontend/test/screen_cases/settled_run.dart: ${entry.id} at '
              '${sizeLabel(size)}: something on the screen moved that nobody '
              'touched (each line says what, from where to where, and the '
              'fix). Fix: keep the room of what arrives late from the first '
              'frame, place a landmark by the page alone, and draw a touch on '
              'the part under the finger alone '
              '(test/helpers/settled_parts.dart).',
        );
      });
    }
  }
  // The widened to-do only shrinks: an entry whose state holds now at its
  // phone fails here until it is taken off, so the list cannot outlive its
  // reason. One state, one phone, one build each.
  final entries = {for (final e in sweptEntries()) e.id: e};
  final phones = {for (final s in sweepSizes) sizeLabel(s): s};
  for (final key in settledWidenedNotYet.keys) {
    if (!mine()) continue;
    testWidgets('$key still moves, or it leaves the to-do', (tester) async {
      final [id, ...at] = key.split('@');
      final entry = entries[id];
      final size = at.length == 1 ? phones[at.single] : null;
      expect(
        entry != null && size != null,
        isTrue,
        reason:
            '$_widenedList: "$key" is not one swept state at one phone. Fix: '
            'write it `<state id>@<size>`, the size one of '
            '${phones.keys.join(', ')}.',
      );
      final problems = await _problemsOf(tester, entry!, size!);
      expect(
        problems,
        isNotEmpty,
        reason:
            '$_widenedList: "$key" holds now, nothing on it moves. Fix: '
            'delete its entry from the list, so the settled check holds it '
            'from here on.',
      );
    });
  }
}

const _widenedList = 'frontend/test/screen_cases/settled_widened_not_yet.dart';

/// What moved on [entry] at [size] that nobody touched, each line with its
/// phone.
Future<List<String>> _problemsOf(
  WidgetTester tester,
  ScreenEntry entry,
  Size size,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final opening = await openingProblems(tester, () async {
    await entry.build!(tester);
    for (var i = 0; i < (entry.frames ?? 10); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  });
  return [
    for (final p in [...opening, ...await touchProblems(tester)])
      'at ${sizeLabel(size)}: $p',
  ];
}
