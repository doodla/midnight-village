import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/features/game/presentation/shell/waiting_tags.dart';

import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

void main() {
  testWidgets('04 in a short browser: a reader can reveal a pending name '
      'outside the visible row without moving Ready or the card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final me = sheet.tenLong(sheet.recordedMe('me_look_stage'));
    sheet.pendingOnly(me, {for (final pair in sheet.tenNames) pair.$1});
    final shell = await ShellSetup.pump(tester, me, textScale: 1.6);
    await shell.settle(tester);
    final names = find.byType(NameTag);
    final slot = tester.getRect(find.byType(WaitingTags));
    final card = find.byType(FaceDownCard);
    final action = find.byType(PrimaryButton);
    final back = tester.getRect(card);
    final ready = tester.getRect(action);
    expect(tester.getRect(names.last).top, greaterThanOrEqualTo(slot.bottom));
    for (final name in [names.last, names.first]) {
      // WidgetTester.ensureVisible scrolls directly, skipping the
      // implicit scrolling policy used by the render tree.
      tester.renderObject<RenderBox>(name).showOnScreen();
      await shell.settle(tester);
      final visible = tester.getRect(name);
      expect(slot.intersect(visible), visible);
      expect(tester.getSemantics(name).value, contains(SpokenCopy.stillToGo));
      expect(tester.getRect(card), back);
      expect(tester.getRect(action), ready);
      expect(shell.posts('/ready/'), 0);
    }
    await shell.close(tester);
  });
}
