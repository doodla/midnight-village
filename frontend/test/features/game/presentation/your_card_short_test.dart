import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart' show withValues;
import '../../../helpers/finger.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

// Desktop Chrome with a short window has no turn-the-phone cover.
void main() {
  for (final (size, scale, count) in const [
    (Size(640, 320), 1.0, 8),
    (Size(640, 320), 1.6, 10),
    (Size(640, 320), 2.0, 10),
    (Size(568, 320), 1.6, 10),
    (Size(640, 360), 1.0, 10),
    (Size(640, 360), 1.3, 8),
    (Size(640, 360), 1.6, 10),
    (Size(640, 360), 2.0, 10),
  ]) {
    for (final ready in [false, true]) {
      testWidgets('04 at $size x$scale, $count seats, ready $ready: the card, '
          'the button and the last wait stay in reach', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final sample = ready ? 'me_look_ready' : 'me_look_stage';
        final me = sheet.tableOf(
          sheet.tenLong(sheet.recordedMe(sample)),
          leave: {for (final pair in sheet.tenNames.skip(count)) pair.$1},
        );
        final pending = sheet.tenNames.take(count).skip(ready ? 1 : 0);
        sheet.pendingOnly(me, {for (final pair in pending) pair.$1});
        final shell = await ShellSetup.pump(tester, me, textScale: scale);
        await shell.settle(tester);
        final card = find.byType(FaceDownCard);
        final button = find.byType(PrimaryButton);
        final clock = find.byType(ClockBanner);
        final tags = find.byType(NameTag);
        final window = Offset.zero & size;
        final back = tester.getRect(card);
        final action = tester.getRect(button);
        final time = tester.getRect(clock);
        void fixed() {
          expect(tester.getRect(card), back);
          expect(tester.getRect(button), action);
          expect(tester.getRect(clock), time);
        }

        for (final box in [back, action]) {
          expect(box.height, greaterThanOrEqualTo(Sizes.finger));
          expect(box.width, greaterThanOrEqualTo(Sizes.finger));
          expect(window.intersect(box), box);
        }
        expect(window.intersect(time), time);
        expect(time.bottom, lessThanOrEqualTo(back.top));
        expect(back.bottom, lessThanOrEqualTo(action.top));
        ButtonPhase phase() => tester.widget<PrimaryButton>(button).phase;
        expect(phase(), ready ? ButtonPhase.done : ButtonPhase.locked);
        expect(tags, findsNWidgets(pending.length));
        for (final tag in tester.widgetList<NameTag>(tags).toList()) {
          final name = find.byWidget(tag);
          await tester.ensureVisible(name);
          await tester.pump();
          final rect = tester.getRect(name);
          expect(rect.top, greaterThanOrEqualTo(action.bottom));
          expect(window.intersect(rect), rect, reason: tag.name);
          expect(
            tester.getSemantics(name).value,
            contains(SpokenCopy.stillToGo),
          );
          fixed();
        }

        // The reader may have left the tags at their last row when the
        // other players finish. The last name must be visible on its own.
        final ids = (me['progress'] as Map)['pending'] as List;
        shell.ws.addServerEvent(
          withValues(ContractSamples.map('ws/game/progress_talk_gone'), {
            'stage': 'look',
            'done': count - 1,
            'needed': count,
            'pending': [ids.first],
            'gone': <int>[],
          }),
        );
        await shell.settle(tester);
        fixed();
        expect(tags, findsOneWidget);
        expect(tester.widget<NameTag>(tags).name, pending.first.$1);
        expect(window.intersect(tester.getRect(tags)), tester.getRect(tags));
        expect(tester.getRect(tags).top, greaterThanOrEqualTo(action.bottom));

        final press = await holdDown(tester, card);
        final face = find.byType(HeldFace);
        final revealed = tester.getRect(face);
        expect(revealed.top, back.top);
        expect(revealed.bottom, greaterThan(action.top));
        expect(window.intersect(revealed), revealed);
        expect(button.hitTestable(), findsNothing);
        expect(tester.getRect(button), action);
        expect(tester.getRect(clock), time);
        await press.up();
        await shell.settle(tester);
        expect(face, findsNothing);
        fixed();
        expect(phase(), ready ? ButtonPhase.done : ButtonPhase.ready);
        expect(shell.posts('/ready/'), 0);
        if (!ready) {
          shell.answerPost('/ready/', 'game/ready_look');
          await pressLikeAFinger(tester, button);
          await tester.pump();
          expect(shell.posts('/ready/'), 1);
        }
        await shell.close(tester);
      });
    }
  }

  testWidgets('04 at 2x: a swipe reaches waiting names, then a hold '
      'survives resizing without pressing Ready', (tester) async {
    const short = Size(640, 320);
    const tall = Size(390, 844);
    tester.view.physicalSize = short;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final me = sheet.tenLong(sheet.recordedMe('me_look_stage'));
    sheet.pendingOnly(me, {for (final pair in sheet.tenNames) pair.$1});
    final shell = await ShellSetup.pump(tester, me, textScale: 2);
    await shell.settle(tester);
    final card = find.byType(FaceDownCard);
    final button = find.byType(PrimaryButton);
    final face = find.byType(HeldFace);
    final tags = find.byType(NameTag);
    final first = tester.getRect(tags.first);
    final back = tester.getRect(card);
    final action = tester.getRect(button);
    await tester.dragFrom(first.center, const Offset(0, -64));
    await shell.settle(tester);
    expect(tester.getRect(tags.first).top, lessThan(first.top));
    expect(tester.getRect(card), back);
    expect(tester.getRect(button), action);
    expect(face, findsNothing);
    expect(shell.posts('/ready/'), 0);

    final press = await holdDown(tester, card);
    final role = tester.widget<HeldFace>(face).content.pages.first;
    for (final size in [tall, short]) {
      tester.view.physicalSize = size;
      await tester.pump();
      await tester.pump();
      final bounds = tester.getRect(face);
      expect((Offset.zero & size).intersect(bounds), bounds);
      expect(tester.widget<HeldFace>(face).content.pages.first.name, role.name);
      expect(button.hitTestable(), findsNothing);
      expect(shell.posts('/ready/'), 0);
    }
    // Read the last line with the same finger, entirely on screen.
    await press.moveTo(const Offset(320, 319));
    await tester.pump();
    await press.moveTo(const Offset(320, 1));
    await tester.pump();
    await tester.pump();
    final last = tester.getRect(
      find.descendant(
        of: face,
        matching: find.text(role.steps!.text.morning.lines.last),
      ),
    );
    expect(tester.getRect(face).intersect(last), last);
    await press.up();
    await shell.settle(tester);
    expect(face, findsNothing);
    expect(find.text(role.name!), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp(RegExp.escape(role.name!))),
      findsNothing,
    );
    expect(tester.getRect(card), back);
    expect(tester.getRect(button), action);
    expect(shell.posts('/ready/'), 0);
    await shell.close(tester);
  });
}
