import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_card.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';

import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

Future<TestGesture> _press(WidgetTester tester) =>
    tester.startGesture(tester.getCenter(find.byKey(BoldNight.ownKey)));

void main() {
  testWidgets('the own card on its way builds nothing: only as it starts and '
      'as it is back', (tester) async {
    final board = BoldHarness(
      tenLong(recordedMe('me_choose_prompt_seer')),
      hour: BoardHour.night,
    );
    await board.pump(tester);
    // The next hour's pictures are in: they build the ground once as they come.
    await board.settle(tester);
    var built = 0;
    debugOnRebuildDirtyWidget = (_, _) => built++;
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    /// How many frames of one way built anything.
    Future<int> way() async {
      var frames = 0;
      for (var i = 0; i < 20; i++) {
        built = 0;
        await tester.pump(const Duration(milliseconds: 60));
        if (built > 0) frames++;
      }
      return frames;
    }

    final finger = await _press(tester);
    expect(await way(), 1, reason: 'the way up');
    expect(find.byType(CardFront), findsOneWidget);
    await finger.up();
    expect(await way(), 2, reason: 'the way back: its start and its end');
    expect(find.byType(CardFront), findsNothing);
    debugOnRebuildDirtyWidget = null;
  });

  for (final (size, scale) in const [
    (Size(411, 915), 1.0),
    (Size(360, 640), 1.0),
    (Size(411, 915), 2.0),
    (Size(360, 640), 2.0),
  ]) {
    testWidgets('the open card can be read on every recorded turn, on '
        '${size.width.round()} by ${size.height.round()}, text times $scale', (
      tester,
    ) async {
      final turns = recordedTurns();
      expect(turns, hasLength(greaterThan(10)));
      for (final turn in turns) {
        final board = BoldHarness(
          recordedMe(turn),
          hour: BoardHour.night,
          textScale: scale,
        );
        await board.pump(tester, size: size);
        final finger = await _press(tester);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(HandCard.way);
        await tester.pump(const Duration(milliseconds: 50));

        final words = find.descendant(
          of: find.byType(CardFront),
          matching: find.byType(RichText),
        );
        final text = tester.renderObject<RenderParagraph>(words);
        final said = text.text.toPlainText();
        expect(said, said.trim(), reason: '$turn: no empty line');
        final front = tester.getRect(find.byType(CardFront));
        final written = tester.getRect(words);
        expect(front.contains(written.topLeft), isTrue, reason: turn);
        expect(front.contains(written.bottomRight), isTrue, reason: turn);
        expect(text.didExceedMaxLines, isFalse, reason: turn);
        final sizes = <double>[];
        final shrunk = tester.getRect(words).width / text.size.width;
        text.text.visitChildren((span) {
          if (span case TextSpan(
            text: final line?,
            style: TextStyle(:final fontSize?),
          ) when line.trim().isNotEmpty) {
            sizes.add(fontSize * shrunk);
            expect(
              fontSize * shrunk,
              greaterThanOrEqualTo(13.9),
              reason: '$turn: "${line.trim()}"',
            );
          }
          return true;
        });
        final name =
            ((text.text as TextSpan).children!.single as TextSpan)
                .style!
                .fontSize! *
            shrunk;
        final card = tester.widget<CardFront>(find.byType(CardFront));
        if (card.content.pages.first.name != null) {
          expect(name, greaterThan(sizes.reduce(math.max)), reason: turn);
        }
        if (scale == 2) {
          expect(
            sizes.reduce(math.min),
            greaterThan(16),
            reason: '$turn: the words grow with the reader\'s text size',
          );
        }
        await finger.up();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpWidget(const SizedBox());
      }
      expect(tester.takeException(), isNull);
    });
  }
}
