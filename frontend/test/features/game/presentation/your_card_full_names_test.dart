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

  for (final size in const [Size(320, 568), Size(360, 640), Size(390, 664)]) {
    for (final textScale in [1.0, 2.0]) {
      final how = '04 at $size, ten full names, text x$textScale';
      testWidgets('$how: half a name at the edge says that more '
          'follow, and a swipe rests on whole rows', (tester) async {
        _phone(tester, size);
        tester.view.padding = const FakeViewPadding(bottom: 34);
        final shell = await ShellSetup.pump(
          tester,
          _table(10),
          textScale: textScale,
        );
        await shell.settle(tester);
        final list = find
            .ancestor(
              of: find.byType(NameTag).first,
              matching: find.byType(Scrollable),
            )
            .first;
        final view = tester.getRect(list);
        List<double> shares() => [
          for (final tag in find.byType(NameTag).evaluate())
            if (tester.getRect(find.byElementPredicate((e) => e == tag))
                case final rect when rect.overlaps(view))
              view.intersect(rect).height / rect.height,
        ];
        expect(view.bottom, closeTo(size.height, 0.01));
        expect(shares().last, closeTo(0.5, 0.15));
        expect(shares().first, 1);

        final position = tester.state<ScrollableState>(list).position;
        await tester.dragFrom(
          Offset(size.width / 2, size.height - 6),
          const Offset(0, -150),
        );
        await shell.settle(tester);
        expect(position.pixels, greaterThan(50), reason: 'from the edge');
        position.jumpTo(0);
        await tester.pump();

        for (final by in [-30.0, -75.0, -400.0, 40.0]) {
          await tester.timedDrag(
            list,
            Offset(0, by),
            const Duration(milliseconds: 200),
          );
          await shell.settle(tester);
          final seen = shares();
          expect([seen.first, seen.last], contains(closeTo(1, 0.01)));
          expect(seen.where((share) => share > 0.99), isNotEmpty);
          if (by == -400) {
            final foot = find
                .byType(NameTag)
                .evaluate()
                .map(
                  (tag) => tester
                      .getRect(find.byElementPredicate((e) => e == tag))
                      .bottom,
                )
                .reduce((a, b) => a > b ? a : b);
            expect(foot, lessThanOrEqualTo(size.height - 34));
          }
        }
        await shell.close(tester);
      });

      testWidgets('$how: as the first player finishes, the names at the end '
          'of the list stay where they are', (tester) async {
        _phone(tester, size);
        final me = _table(10);
        final shell = await ShellSetup.pump(tester, me, textScale: textScale);
        await shell.settle(tester);
        final tags = find.byType(NameTag);
        final last = find.byWidget(
          tester
              .widgetList<NameTag>(tags)
              .reduce(
                (a, b) =>
                    tester.getTopLeft(find.byWidget(a)).dy >
                        tester.getTopLeft(find.byWidget(b)).dy
                    ? a
                    : b,
              ),
        );
        final name = tester.widget<NameTag>(last).name;
        await tester.ensureVisible(last);
        await shell.settle(tester);
        double at() => tester
            .getRect(
              find.byWidgetPredicate((w) => w is NameTag && w.name == name),
            )
            .top;
        final stood = at();
        final progress = me['progress'] as Map<String, dynamic>;
        shell
          ..answerMe({
            ...me,
            'progress': {
              ...progress,
              'pending': (progress['pending'] as List).skip(1).toList(),
            },
          })
          ..resume();
        final drift = <double>[];
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          drift.add((at() - stood).abs());
        }
        expect(tags, findsNWidgets(9));
        expect(drift.reduce((a, b) => a > b ? a : b), lessThan(1));
        await shell.close(tester);
      });
    }
  }
}
