import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_places.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';

import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

/// The painted night on the phone of a player it asks nothing of.
void main() {
  final mason = ChoosePrompt.fromMe(recordedMe('me_choose_prompt_mason'));
  for (final (sample, title, mark, words) in [
    ('me_choose_prompt_window1_sleeper', NightCopy.nightFalls, 1, 0),
    ('me_choose_prompt_mason', mason.kind.title, 0, 1),
  ]) {
    testWidgets('$sample: what the title and the foot say', (tester) async {
      final handle = tester.ensureSemantics();
      const size = Size(320, 568);
      final board = BoldHarness(recordedMe(sample), hour: BoardHour.night);
      await board.pump(tester, size: size);
      expect(find.text(title), findsOneWidget);
      expect(find.text(NightCopy.nothingToDo), findsNWidgets(words));
      final waits = find.byType(WaitingMark);
      expect(waits, findsNWidgets(mark));
      expect(
        find.bySemanticsLabel(SpokenCopy.wait),
        findsNWidgets(mark),
        reason: 'the hourglass is read out',
      );
      if (mark == 1) {
        final at = tester.getRect(waits);
        final foot = size.height - BoardPlaces(size: size, friends: 6).foot;
        expect(at.top, greaterThanOrEqualTo(foot), reason: 'on the ground');
        expect(at.bottom, lessThanOrEqualTo(size.height));
      }

      // Under the open card nothing is said: the card may say something to do.
      final hold = await tester.startGesture(
        tester.getCenter(find.byKey(BoldNight.ownKey)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(waits, findsNothing);
      expect(find.text(NightCopy.nothingToDo), findsNothing);
      await hold.up();
      await tester.pumpAndSettle();
      expect(waits, findsNWidgets(mark));
      handle.dispose();
    });
  }
}
