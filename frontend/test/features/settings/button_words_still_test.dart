import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../helpers/finger.dart';
import '../../helpers/sheet/sheet_data.dart' as sheet;
import '../../helpers/shell_setup.dart';

// The big button is as wide on every screen, and leaves the settings' cog its
// corner. Words that need two lines on it move nothing above it: a card or a
// slip that took another size under the finger was cut anew, all of them.

/// The player the recorded vote is for.
const _longest = 'Wilhelmina Thornbury';

void main() {
  Map<String, Rect> places<T extends Widget>(
    WidgetTester tester,
    String? Function(T) nameOf,
  ) => {
    for (final e in find.byType(T).evaluate())
      ?nameOf(e.widget as T): tester.getRect(find.byWidget(e.widget)),
  };

  Future<ShellSetup> show(
    WidgetTester tester,
    String sample,
    double width,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(width, width * 2);
    addTearDown(tester.view.reset);
    final me = sheet.recordedMe(sample);
    sheet.tableOf(me, rename: {...sheet.longNames, 'Dev': _longest});
    final s = await ShellSetup.pump(tester, me, learned: {...Cue.values});
    await s.settle(tester);
    return s;
  }

  for (final width in [360.0, 411.0]) {
    testWidgets('06 at $width: no card moves as the two with the longest '
        'names are picked', (tester) async {
      final s = await show(tester, 'me_choose_prompt_troublemaker', width);
      Map<String, Rect> at() =>
          places<FaceDownCard>(tester, (card) => card.ownerName);
      final before = at();
      final names = [...before.keys]
        ..sort((a, b) => b.length.compareTo(a.length));
      final button = tester.getSize(find.byType(PrimaryButton).last);
      for (final name in names.take(2)) {
        await pressLikeAFinger(tester, find.text(name).last);
        await s.settle(tester);
      }
      expect(tester.getSize(find.byType(PrimaryButton).last), button);
      final now = at();
      for (final name in before.keys) {
        expect(now[name]!.size, before[name]!.size, reason: name);
      }
    });

    testWidgets('09 at $width: no slip moves as the longest name is picked', (
      tester,
    ) async {
      final s = await show(tester, 'me_voting_unpicked', width);
      s.answerPost('/vote/', 'game/vote_picked');
      Map<String, Rect> at() => places<VoteSlip>(tester, (slip) => slip.name);
      final before = at();
      final button = tester.getSize(find.byType(PrimaryButton).last);
      await pressLikeAFinger(tester, find.text(_longest).last);
      await s.settle(tester);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton).last).label,
        'Vote for $_longest',
      );
      expect(tester.getSize(find.byType(PrimaryButton).last), button);
      final now = at();
      for (final name in before.keys) {
        expect(now[name]!.size, before[name]!.size, reason: name);
      }
    });
  }
}
