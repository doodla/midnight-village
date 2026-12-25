// 03 on the painted board as pictures, to lay beside its drawing: one PNG a
// state. Not part of `just flutter-test`:
//
//   flutter test test_screens/bold_deck_pictures_test.dart \
//     --dart-define=BOLD_PICTURES_DIR=/some/folder
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/design_system/board/bold_harness.dart' show screenshot;
import '../test/design_system/board/deck_harness.dart';

const _dir = String.fromEnvironment(
  'BOLD_PICTURES_DIR',
  defaultValue: 'build/bold_deck',
);

void main() {
  for (final size in const [Size(411, 915), Size(360, 640), Size(360, 560)]) {
    for (final (state, page) in deckStates) {
      final name = '${size.width.round()}x${size.height.round()}-cards-$state';
      testWidgets(name, (tester) async {
        debugDisableShadows = false;
        await page().pump(tester, size: size, ratio: 2);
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
