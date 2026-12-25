import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';

import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

void main() {
  testWidgets('rebuilds on a hold, frame by frame', (tester) async {
    final board = BoldHarness(
      tenLong(recordedMe('me_choose_prompt_seer')),
      hour: BoardHour.night,
    );
    await board.pump(tester);
    final built = <String, int>{};
    var n = 0;
    debugOnRebuildDirtyWidget = (e, _) {
      n++;
      final k = '${e.widget.runtimeType}';
      built[k] = (built[k] ?? 0) + 1;
    };
    void say(String what) {
      debugPrint(
        'R $what: $n '
        '${(built.entries.toList()..sort((a, b) => b.value - a.value)).take(8).map((e) => '${e.key}:${e.value}').join(' ')}',
      );
      n = 0;
      built.clear();
    }

    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(BoldNight.ownKey)),
    );
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      say('held ${60 * (i + 1)} ms');
    }
    await finger.up();
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      say('let go ${60 * (i + 1)} ms');
    }
    await tester.pumpWidget(board.build());
    say('parent rebuilt');
    debugOnRebuildDirtyWidget = null;
  });
}
