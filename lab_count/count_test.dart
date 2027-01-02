import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/deckle.dart';
import 'package:midnight_village/design_system/primitives/paper_surface.dart';
import 'package:midnight_village/features/speed/speed_pages.dart';
import 'package:midnight_village/features/speed/recording.dart';
import 'package:midnight_village/features/speed/speed_run.dart';
import 'package:midnight_village/features/speed/speed_scope.dart';
import 'package:midnight_village/inv_canvas.dart';
import 'inv_binding.dart';
import '../features/speed/speed_pump.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.instance as Inv;
  for (final connected in [true, false]) {
    testWidgets('count connected $connected', (tester) async {
      DeckleBorder.whole = true;
      PaperSurface.enabled = true;
      PaperSurface.limit = PaperSurface.limitFor(8);
      asAPhone(tester, const Size(411, 915));
      await storeInMemory();
      invOn = true;
      final moments = <String, List<Object>>{};
      var text = recordedText();
      if (connected) text = text.replaceAll('"connected":false', '"connected":true');
      final run = speedRun(
        tester,
        load: () async => Recording.parse(text),
        onPicture: (m) {
          if (m == '') {
            PaperSurface.made.clear();
            return;
          }
          final (out, marks) = binding.read();
          (moments[m] ??= []).add({'ops': out, 'marks': marks, 'kept': PaperSurface.pixels, 'made': List.of(PaperSurface.made)});
          PaperSurface.made.clear();
        },
      );
      await tester.pumpWidget(SpeedApp(run: run));
      final over = run.start();
      await pumpSpeedUntil(tester, () => run.value is SpeedDone || run.value is SpeedBroken);
      await over;
      if (run.value case SpeedBroken(:final halt)) debugPrint('BROKEN $halt');
      File('${Platform.environment['INV_OUT']}-$connected.json').writeAsStringSync(jsonEncode(moments));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      invOn = false;
      PaperSurface.enabled = false;
    }, timeout: const Timeout(Duration(minutes: 20)));
  }
}
