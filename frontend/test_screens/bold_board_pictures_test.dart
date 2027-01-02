// The painted board as pictures, to lay beside its drawing: one PNG a state,
// at the drawing's sizes. Not part of `just flutter-test`:
//
//   flutter test test_screens/bold_board_pictures_test.dart \
//     --dart-define=BOLD_PICTURES_DIR=/some/folder
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';

import '../test/design_system/board/bold_harness.dart';
import '../test/helpers/sheet/sheet_data.dart';

const _dir = String.fromEnvironment(
  'BOLD_PICTURES_DIR',
  defaultValue: 'build/bold_board',
);

void main() {
  // Few friends, a notch, the largest text, and the board while it waits.
  for (final (state, size, friends, text, inset) in const [
    ('5-friends', Size(390, 844), 5, 1.0, 47.0),
    ('4-friends', Size(360, 740), 4, 1.0, 0.0),
    ('5-friends', Size(412, 760), 5, 1.0, 0.0),
    ('text-2', Size(390, 844), 10, 2.0, 47.0),
    ('text-2', Size(360, 640), 10, 2.0, 0.0),
    ('text-2', Size(320, 568), 10, 2.0, 0.0),
    ('3-friends', Size(411, 915), 3, 1.0, 0.0),
    ('3-friends', Size(320, 568), 3, 1.0, 0.0),
    ('5-friends', Size(411, 915), 5, 1.0, 0.0),
    ('5-friends', Size(320, 568), 5, 1.0, 0.0),
    ('text-2', Size(411, 915), 10, 2.0, 0.0),
    ('offline', Size(320, 568), 10, 1.0, 0.0),
    ('offline-text-2', Size(320, 568), 10, 2.0, 0.0),
    ('4-friends', Size(360, 640), 4, 1.0, 0.0),
    ('text-2', Size(320, 454), 10, 2.0, 0.0),
    ('waiting', Size(390, 844), 10, 1.0, 47.0),
    ('failing', Size(411, 915), 10, 1.0, 0.0),
    ('failing', Size(360, 640), 10, 1.0, 0.0),
    ('failing-text-2', Size(411, 915), 10, 2.0, 0.0),
    ('failing-text-2', Size(360, 640), 10, 2.0, 0.0),
    ('offline', Size(411, 915), 10, 1.0, 0.0),
    ('offline', Size(360, 640), 10, 1.0, 0.0),
    ('offline', Size(320, 454), 10, 1.0, 0.0),
    ('offline-text-2', Size(411, 915), 10, 2.0, 0.0),
    ('offline-text-2', Size(360, 640), 10, 2.0, 0.0),
  ]) {
    final name = '${size.width.round()}x${size.height.round()}-$state';
    testWidgets(name, (tester) async {
      debugDisableShadows = false;
      final board = BoldHarness(
        tenLong(recordedMe('me_choose_prompt_seer')),
        friends: friends,
        textScale: text,
        inset: inset,
        waiting: state == 'waiting' || state.startsWith('failing'),
        failing: state.startsWith('failing'),
        offline: state.startsWith('offline'),
      );
      await board.pump(tester, size: size, ratio: 2);
      await board.settle(tester);
      await _save(tester, name);
      debugDisableShadows = true;
    });
  }

  // The own card held open: the largest text, a lost line, a sleeper's turn
  // and a long clock.
  for (final (state, turn, text, seconds) in const [
    ('open-text-2', 'me_choose_prompt_seer', 2.0, 14),
    ('open-longest-text-2', 'me_choose_prompt_drunk', 2.0, 14),
    ('open-offline', 'me_choose_prompt_seer', 1.0, 14),
    ('sleeper', 'me_choose_prompt_window1_sleeper', 1.0, 14),
    ('sleeper-open', 'me_choose_prompt_window1_sleeper', 1.0, 14),
    ('long-clock', 'me_choose_prompt_seer', 1.0, 120),
    ('long-clock-text-2', 'me_choose_prompt_seer', 2.0, 120),
  ]) {
    for (final size in const [Size(411, 915), Size(360, 640), Size(320, 568)]) {
      final name = '${size.width.round()}x${size.height.round()}-$state';
      testWidgets(name, (tester) async {
        debugDisableShadows = false;
        final board = BoldHarness(
          tenLong(recordedMe(turn)),
          textScale: text,
          offline: state.endsWith('offline'),
        )..seconds = seconds;
        await board.pump(tester, size: size, ratio: 2);
        await board.settle(tester);
        if (!state.contains('open')) {
          await _save(tester, name);
        } else {
          final finger = await tester.startGesture(
            tester.getCenter(find.byKey(BoldNight.ownKey)),
          );
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
          await _save(tester, name);
          await finger.up();
          await board.settle(tester);
        }
        debugDisableShadows = true;
      });
    }
  }

  // Every hour with the night's cards on it: the evening goes through them.
  for (final size in const [Size(411, 915), Size(320, 568)]) {
    final phone = '${size.width.round()}x${size.height.round()}';
    testWidgets('$phone-10 by day and at sunset', (tester) async {
      debugDisableShadows = false;
      final board = BoldHarness(tenLong(recordedMe('me_choose_prompt_seer')));
      await board.pump(tester, size: size, ratio: 2);
      await board.settle(tester);
      for (final hour in [BoardHour.day, BoardHour.sunset]) {
        board
          ..hour = hour
          ..stills = 0;
        await tester.pumpWidget(board.build());
        await board.settle(tester);
        await _save(tester, '$phone-10-${hour.name}');
      }
      debugDisableShadows = true;
    });
  }

  for (final size in const [
    Size(411, 915),
    Size(360, 640),
    Size(360, 560),
    Size(390, 844),
    Size(320, 568),
    Size(320, 454),
  ]) {
    testWidgets('${size.width.round()}x${size.height.round()}', (tester) async {
      debugDisableShadows = false;
      final name = '${size.width.round()}x${size.height.round()}-10';
      Future<void> save(String state) => _save(tester, '$name-$state');

      final board = BoldHarness(
        tenLong(recordedMe('me_choose_prompt_seer')),
        hour: BoardHour.dusk,
      );
      await board.pump(tester, size: size, ratio: 2);
      await save('dusk');
      board.hour = null;
      await tester.pumpWidget(board.build());
      await board.unpack(tester);
      await tester.pump(const Duration(milliseconds: 1300));
      await save('between');
      await board.settle(tester);
      await save('night');
      final finger = await tester.startGesture(
        tester.getCenter(find.byKey(BoldNight.ownKey)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 300));
      await save('opening');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await save('open');
      await finger.up();
      await board.settle(tester);
      await save('closed');
      debugDisableShadows = true;
    });
  }
}

Future<void> _save(WidgetTester tester, String name) async {
  final image = await screenshot(tester);
  final png = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.png),
  );
  image.dispose();
  File('$_dir/$name.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png!.buffer.asUint8List());
}
