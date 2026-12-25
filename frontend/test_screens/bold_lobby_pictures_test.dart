// 02 on the painted board as pictures, to lay beside its drawing: one PNG a
// state. Not part of `just flutter-test`:
//
//   flutter test test_screens/bold_lobby_pictures_test.dart \
//     --dart-define=BOLD_PICTURES_DIR=/some/folder
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/design_system/board/bold_harness.dart' show screenshot;
import '../test/design_system/board/lobby_harness.dart';

const _dir = String.fromEnvironment(
  'BOLD_PICTURES_DIR',
  defaultValue: 'build/bold_lobby',
);

void main() {
  for (final size in const [Size(411, 915), Size(360, 640), Size(360, 560)]) {
    for (final (state, table) in lobbyStates) {
      final name = '${size.width.round()}x${size.height.round()}-$state';
      testWidgets(name, (tester) async {
        debugDisableShadows = false;
        await table().pump(tester, size: size, ratio: 2);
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
