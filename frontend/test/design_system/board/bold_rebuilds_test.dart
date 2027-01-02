import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';

import '../../helpers/rebuilt_for_nothing.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

/// Only what changed on the painted night is built again: each number is the
/// most parts a moment may build, and may only go down.
void main() {
  testWidgets('ten at the table: a picture, a message and the own card', (
    tester,
  ) async {
    final board = BoldHarness(tenLong(recordedMe('me_choose_prompt_seer')));
    // One friend's token is slow: the night does not wait for it.
    board.asked.late = '/tokens/hare';
    final count = RebuiltForNothing()..start();
    addTearDown(count.stop);
    final built = <String, int>{};
    void done(String what) => built[what] = count.take().built;
    Future<void> way() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await board.first(tester);
    await board.readTogether(tester);
    expect(board.asked.paths, isNotEmpty);
    await board.unpack(tester);
    await board.settle(tester);
    done('the board came up, and the night');
    expect(board.asked.waiting, 1);
    board.asked.letCome();
    await board.landed(tester);
    done('one picture came');
    await board.tell(tester, () {});
    done('a message that changes nothing');
    await board.tell(tester, () => board.offline = true);
    done('the phone lost the server');
    final hold = await tester.startGesture(
      tester.getCenter(find.byKey(BoldNight.ownKey)),
    );
    await way();
    done('the own card held');
    await hold.up();
    await way();
    done('and let go');
    await tester.pumpWidget(const SizedBox());
    count.stop();
    const most = {
      'the board came up, and the night': 148,
      'one picture came': 12,
      'a message that changes nothing': 41,
      'the phone lost the server': 41,
      'the own card held': 15,
      'and let go': 15,
    };
    expect(built.keys, most.keys);
    for (final MapEntry(key: moment, :value) in built.entries) {
      expect(
        value,
        lessThanOrEqualTo(most[moment]!),
        reason: '$moment: $built',
      );
    }
  });
}
