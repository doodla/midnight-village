// WIP. The vote's end filmed through the real shell, one PNG per 50 ms, for a
// film beside main's. `flutter test --dart-define=ENV=dev --dart-define=OUT=/folder
// [--dart-define=W=360 --dart-define=H=640] test_screens/vote_end_film_test.dart`.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import '../test/helpers/outcome_samples.dart';
import '../test/helpers/shell_setup.dart';

const _out = String.fromEnvironment('OUT');
const _late = bool.fromEnvironment('LATE');
const _w = int.fromEnvironment('W', defaultValue: 411);
const _h = int.fromEnvironment('H', defaultValue: 838);

Future<void> _pictures(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    final images = [
      for (final e in find.byType(Image).evaluate())
        ((e.widget as Image).image, e),
    ];
    await tester.runAsync(
      () => Future.wait([for (final (p, c) in images) precacheImage(p, c)]),
    );
    await tester.pump();
  }
}

void main() {
  testWidgets('film', (tester) async {
    tester.view.physicalSize = Size(_w * 1.0, _h * 1.0);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    WidgetsApp.debugAllowBannerOverride = false;
    addTearDown(() => WidgetsApp.debugAllowBannerOverride = true);
    debugDisableShadows = false;
    Directory(_out).createSync(recursive: true);
    final results = recordedResults('results_doppelganger');
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_voting_locked'),
      learned: Cue.values.toSet(),
      before: (s) {
        if (!_late) s.answerResults(results);
      },
    );
    await s.settle(tester);
    await _pictures(tester);
    Future<void> shot(int at) async {
      final png = await tester.runAsync(() async {
        final i = await captureImage(tester.binding.rootElement!);
        final b = await i.toByteData(format: ui.ImageByteFormat.png);
        i.dispose();
        return b!.buffer.asUint8List();
      });
      File('$_out/${at.toString().padLeft(5, '0')}.png').writeAsBytesSync(png!);
    }

    s.answerMe(resultsMeFor(results, viewer: 'Ben', host: 'Ana'));
    s.resume();
    final end = _late ? find.byType(EndWaiting) : find.byType(EndBoardView);
    for (var i = 0; i < 60 && end.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 5));
    }
    await tester.pump();
    await _pictures(tester);
    await shot(0);
    for (var at = 50; at <= 4200; at += 50) {
      await tester.pump(const Duration(milliseconds: 50));
      if (at % 200 == 50) await _pictures(tester);
      await shot(at);
    }
    debugDisableShadows = true;
    await s.close(tester);
  });
}
