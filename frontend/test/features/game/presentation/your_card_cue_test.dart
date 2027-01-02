import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/primitives/card_back_paper.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/tilted_paper.dart';
import 'package:midnight_village/design_system/teach/hold_cue.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/design_system/teach/teach_once.dart';
import 'package:midnight_village/features/game/presentation/shell/waiting_tags.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/finger.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

void main() {
  for (final (size, scale, beside, learned) in const [
    (Size(640, 320), 2.0, true, false),
    (Size(568, 320), 1.6, true, true),
    (Size(640, 360), 1.0, false, false),
    (Size(390, 844), 1.0, false, false),
  ]) {
    testWidgets('04 at $size x$scale: one readable Hold on the target, '
        'only while teaching', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final me = sheet.tenLong(sheet.recordedMe('me_look_stage'));
      sheet.pendingOnly(me, {for (final pair in sheet.tenNames) pair.$1});
      final shell = await ShellSetup.pump(
        tester,
        me,
        textScale: scale,
        learned: {if (learned) Cue.hold},
      );
      await shell.settle(tester);
      final word = find.text(CommonCopy.hold);
      final card = find.byType(FaceDownCard);
      final back = find.byType(CardBackPaper);
      final frame = tester.getRect(card);
      final picture = tester.getRect(back);
      if (learned) {
        expect(word, findsNothing);
        await pressLikeAFinger(tester, find.byType(PrimaryButton));
        await tester.pump();
      }
      expect(word, findsOneWidget);
      expect(tester.getRect(back), picture);
      final label = tester.getRect(word);
      expect(frame.intersect(label), label);
      final font = tester.widget<Text>(word).style!.fontSize!;
      final drawn = MediaQuery.textScalerOf(tester.element(word)).scale(font);
      expect(drawn, greaterThanOrEqualTo(HoldCue.wordFloor));
      expect(label.left > picture.right, beside);
      if (size.width > size.height) {
        final slot = tester.getRect(find.byType(WaitingTags));
        var visible = 0;
        for (final tag in tester.widgetList<NameTag>(find.byType(NameTag))) {
          final paper = tester.getRect(
            find
                .descendant(
                  of: find.byWidget(tag),
                  matching: find.byType(TiltedPaper),
                )
                .first,
          );
          final exposed = slot.intersect(paper);
          if (exposed.height <= precisionErrorTolerance) continue;
          // Whole, or leaving at the screen's own edge.
          if (paper.bottom > size.height) {
            expect(exposed.bottom, size.height);
            continue;
          }
          expect(
            exposed.height,
            closeTo(paper.height, precisionErrorTolerance),
          );
          visible++;
        }
        expect(visible, greaterThan(0));
      }
      if (learned) {
        await tester.pump(TeachOnce.replayFor);
      } else {
        final held = await holdDown(tester, word);
        expect(find.byType(HeldFace), findsOneWidget);
        await held.up();
        await shell.settle(tester);
      }
      expect(word, findsNothing);
      expect(tester.getRect(card), frame);
      expect(shell.posts('/ready/'), 0);
      await shell.close(tester);
    });
  }
}
