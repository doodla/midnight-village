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
  for (final size in const [
    Size(411, 915),
    Size(360, 640),
    Size(390, 844),
    Size(320, 454),
  ]) {
    testWidgets('${size.width.round()}x${size.height.round()}', (tester) async {
      debugDisableShadows = false;
      final name = '${size.width.round()}x${size.height.round()}-10';
      Future<void> save(String state) async {
        final image = await screenshot(tester);
        final png = await tester.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.png),
        );
        image.dispose();
        File('$_dir/$name-$state.png')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      }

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
