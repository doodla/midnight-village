// The painted board's still end as pictures, to lay beside its drawing: one PNG
// a state and size. Not part of `just flutter-test`:
//
//   flutter test test_screens/bold_end_pictures_test.dart \
//     --dart-define=BOLD_PICTURES_DIR=/some/folder
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';

import '../test/design_system/board/bold_harness.dart' show screenshot;
import '../test/features/game/domain/end_bold_cases.dart';
import '../test/features/game/presentation/bold_end_harness.dart';

const _dir = String.fromEnvironment(
  'BOLD_PICTURES_DIR',
  defaultValue: 'build/bold_end',
);

const _five = ['Bea', 'Dev', 'Eli', 'Ann', 'Eve'];
const _fiveRoles = ['villager', 'werewolf', 'minion', 'drunk', 'seer'];

final _states = <String, BoldEndHarness Function(double text)>{
  'five': (text) => BoldEndHarness(
    boldTable(
      _five,
      roles: _fiveRoles,
      votes: const [1, 0, 0, 1, 1],
      hanged: const [1],
      winners: const [0, 3, 4],
    ),
    textScale: text,
  ),
  'ten': (text) => BoldEndHarness(boldTableOf(10), textScale: text),
  'two-hanged': (text) => BoldEndHarness(
    endCases.firstWhere((c) => c.name.startsWith('16c')),
    textScale: text,
  ),
  'nobody': (text) => BoldEndHarness(
    endCases.firstWhere((c) => c.name.startsWith('17b')),
    host: false,
    hostName: 'Ann',
    textScale: text,
  ),
  'hunter': (text) => BoldEndHarness(
    endCases.firstWhere((c) => c.name.startsWith('12b')),
    host: false,
    hostName: 'Ann',
    textScale: text,
  ),
  'tanner': (text) => BoldEndHarness(
    endCases.firstWhere((c) => c.name.startsWith('16a')),
    textScale: text,
  ),
  'nobody-wins': (text) => BoldEndHarness(
    endCases.firstWhere((c) => c.name.startsWith('14 ')),
    textScale: text,
  ),
  'doppelganger-marks': (text) => BoldEndHarness(
    endCases.firstWhere((c) => c.name.startsWith('18 ')),
    host: false,
    hostName: 'Ann',
    marks: const EndMarks(again: {1, 4, 5}, left: {3}),
    textScale: text,
  ),
  'tie': (text) => BoldEndHarness(
    endCases.firstWhere((c) => c.name.startsWith('17e')),
    textScale: text,
  ),
  'long': (text) => BoldEndHarness(
    boldTableOf(10, names: longBoldNames),
    viewer: longBoldNames.last,
    host: false,
    hostName: longBoldNames.first,
    textScale: text,
  ),
  'long-five': (text) => BoldEndHarness(
    boldTableOf(5, names: longBoldNames),
    viewer: longBoldNames[4],
    host: false,
    hostName: longBoldNames[1],
    textScale: text,
  ),
};

void main() {
  for (final MapEntry(key: state, value: make) in _states.entries) {
    for (final (size, text) in [
      (const Size(360, 640), 1.0),
      (const Size(411, 915), 1.0),
      if (state == 'long' || state == 'ten') (const Size(360, 640), 1.6),
    ]) {
      final name = [
        '${size.width.round()}x${size.height.round()}',
        state,
        if (text > 1) 'text-$text',
      ].join('-');
      testWidgets(name, (tester) async {
        debugDisableShadows = false;
        await make(text).pump(tester, size: size, ratio: 2, pictures: true);
        await tester.pump(const Duration(seconds: 3));
        final image = await screenshot(tester);
        final png = await tester.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.png),
        );
        image.dispose();
        File('$_dir/$name.png')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
        debugDisableShadows = true;
      });
    }
  }
}
