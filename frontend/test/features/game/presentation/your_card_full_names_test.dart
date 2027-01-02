import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/finger.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';
import '../../../helpers/truncated_text.dart';

Map<String, dynamic> _table(int count) =>
    sheet.tenFull(sheet.recordedMe('me_look_stage'), count: count);

void _phone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

// Ten first and last names took the whole page: the card was gone, and with it
// the only way to "Ready".
void main() {
  for (final size in const [
    Size(320, 480),
    Size(320, 568),
    Size(360, 520),
    Size(360, 560),
    Size(375, 548),
    Size(390, 664),
    Size(411, 760),
  ]) {
    for (final count in [8, 10]) {
      for (final textScale in [1.0, 1.3, 2.0]) {
        testWidgets('04 at $size, $count full names, text x$textScale: the '
            'card keeps its height, every name can be read whole, and a hold '
            'opens Ready', (tester) async {
          _phone(tester, size);
          final shell = await ShellSetup.pump(
            tester,
            _table(count),
            textScale: textScale,
          );
          await shell.settle(tester);
          final window = Offset.zero & size;
          final card = find.byType(FaceDownCard);
          final button = find.byType(PrimaryButton);
          final back = tester.getRect(card);
          final action = tester.getRect(button);
          expect(
            back.height,
            greaterThanOrEqualTo(YourCardScreen.leastCard),
            reason: 'the card',
          );
          expect(window.intersect(back), back);
          expect(window.intersect(action), action);
          expect(back.bottom, lessThanOrEqualTo(action.top));
          expect(truncatedText(tester), isEmpty);

          final tags = find.byType(NameTag);
          expect(tags, findsNWidgets(count));
          for (final tag in tester.widgetList<NameTag>(tags).toList()) {
            await tester.ensureVisible(find.byWidget(tag));
            await tester.pump();
            final rect = tester.getRect(find.byWidget(tag));
            expect(window.intersect(rect), rect, reason: tag.name);
            expect(rect.top, greaterThanOrEqualTo(action.bottom));
          }
          expect(tester.getRect(card), back);
          expect(tester.getRect(button), action);

          ButtonPhase phase() => tester.widget<PrimaryButton>(button).phase;
          expect(phase(), ButtonPhase.locked);
          final press = await holdDown(tester, card);
          final face = tester.getRect(find.byType(HeldFace));
          expect(window.intersect(face), face);
          expect(face.height, greaterThan(back.height));
          await press.up();
          await shell.settle(tester);
          expect(phase(), ButtonPhase.ready);
          shell.answerPost('/ready/', 'game/ready_look');
          await pressLikeAFinger(tester, button);
          await tester.pump();
          expect(shell.posts('/ready/'), 1);
          await shell.close(tester);
        });
      }
    }
  }

  testWidgets('04 at 411x760, ten full names: every tag is in view without a '
      'swipe', (tester) async {
    const size = Size(411, 760);
    _phone(tester, size);
    final shell = await ShellSetup.pump(tester, _table(10));
    await shell.settle(tester);
    final tags = find.byType(NameTag);
    expect(
      find.ancestor(of: tags.first, matching: find.byType(Scrollable)),
      findsNothing,
    );
    for (final tag in tester.widgetList(tags)) {
      final rect = tester.getRect(find.byWidget(tag));
      expect((Offset.zero & size).intersect(rect), rect);
    }
    await shell.close(tester);
  });
}
