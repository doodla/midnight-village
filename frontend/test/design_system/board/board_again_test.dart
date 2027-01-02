import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_places.dart';
import 'package:midnight_village/design_system/board/board_sign.dart';
import 'package:midnight_village/design_system/board/board_title.dart';
import 'package:midnight_village/design_system/board/board_words.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/primitives/hanging_lantern.dart';
import 'package:midnight_village/design_system/primitives/screen_lantern.dart';
import 'package:flutter/widgets.dart';

import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

/// What the board says in words of its own: "Try again" and its title.
void main() {
  final seer = tenLong(recordedMe('me_choose_prompt_seer'));

  for (final size in const [Size(320, 454), Size(360, 640), Size(411, 915)]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('what the night needs did not come: "Try again" stands left '
          'of the lamp, on $size, text x$scale', (tester) async {
        final board = BoldHarness(
          seer,
          waiting: true,
          failing: true,
          textScale: scale,
        );
        await board.pump(tester, size: size);
        final ground = tester.widget<BoardGround>(find.byType(BoardGround));
        final scrap = tester.getRect(find.byType(TryAgain));
        final lamp = ground.places.bands.lamp;
        expect(scrap.overlaps(lamp), isFalse);
        expect(lamp.left - scrap.right, inInclusiveRange(0, 16));
        expect(scrap.top, lessThan(lamp.bottom));
        expect(scrap.top, greaterThanOrEqualTo(ground.places.title.foot));
        expect(scrap.left, greaterThanOrEqualTo(8));
        expect(scrap.height, greaterThanOrEqualTo(48));
        expect(find.byType(HangingLantern), findsNothing, reason: 'one lamp');
        await tester.pumpWidget(const SizedBox());
        await away(tester);
      });
    }
  }

  for (final size in const [
    Size(320, 454),
    Size(320, 568),
    Size(360, 640),
    Size(411, 915),
  ]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('offline in a night of ten: "Try again" left of the lamp, '
          'on no card and no name, and nothing else changes, on $size, text '
          'x$scale', (tester) async {
        final handle = tester.ensureSemantics();
        final board = BoldHarness(
          tenLong(recordedMe('me_choose_prompt_seer')),
          hour: BoardHour.night,
          textScale: scale,
        );
        await board.pump(tester, size: size);
        BoardGround ground() => tester.widget(find.byType(BoardGround));
        BoardPlaces placed() =>
            tester.widget<BoardTitle>(find.byType(BoardTitle)).places;
        final places = placed();
        expect(find.byType(TryAgain), findsNothing);
        expect(find.bySemanticsLabel(BannerCopy.offline), findsNothing);

        board.offline = true;
        await tester.pumpWidget(board.build());
        await tester.pump();
        expect(placed(), same(places));
        expect(ground().hour, BoardHour.night);
        expect(find.bySemanticsLabel(BannerCopy.offline), findsOneWidget);
        final scrap = tester.getRect(find.byType(TryAgain));
        final lamp = places.bands.lamp;
        expect(scrap.overlaps(lamp), isFalse);
        expect(lamp.left - scrap.right, inInclusiveRange(0, 16));
        expect(scrap.width, greaterThanOrEqualTo(48));
        expect(scrap.height, greaterThanOrEqualTo(48));
        final signs = find.byType(BoardSign);
        expect(signs, findsNWidgets(10));
        for (final at in [
          for (var i = 0; i < 10; i++) places.cardAt(i),
          for (var i = 0; i < 3; i++) places.centerAt(i),
          for (var i = 0; i < 10; i++) tester.getRect(signs.at(i)),
        ]) {
          expect(scrap.overlaps(at), isFalse, reason: '$scrap on $at');
        }
        await pressLikeAFinger(tester, find.byType(TryAgain));
        expect(board.retries, 1);
        expect(ScreenLantern.owned.value, 1, reason: 'no other lantern');

        board.offline = false;
        await tester.pumpWidget(board.build());
        await tester.pump();
        expect(find.byType(TryAgain), findsNothing);
        expect(ScreenLantern.owned.value, 0);
        handle.dispose();
      });
    }
  }

  testWidgets('a larger text never makes a title smaller, and none is cut', (
    tester,
  ) async {
    for (final size in const [
      Size(320, 454),
      Size(360, 640),
      Size(390, 844),
      Size(411, 915),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final prompt in NightPrompt.values) {
        var last = 0.0;
        for (final text in [1.0, 1.1, 1.3, 1.6, 2.0]) {
          await pumpSkinned(
            tester,
            BoardTitle(
              places: BoardPlaces(size: size, friends: 10, textScale: text),
              title: prompt.title,
              countdown: Countdown.held(48),
            ),
          );
          final why = '${prompt.title} at $size, text x$text';
          final words = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.text(prompt.title),
              matching: find.byType(RichText),
            ),
          );
          final now = (words.text as TextSpan).style!.fontSize!;
          expect(now, greaterThanOrEqualTo(last - 0.01), reason: why);
          expect(words.didExceedMaxLines, isFalse, reason: why);
          expect(
            tester.getSize(find.byType(BoardTitle)).width,
            lessThanOrEqualTo(size.width),
            reason: why,
          );
          last = now;
        }
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('at the plain text size a long title takes two lines where that '
      'is larger', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final title = NightPrompt.values
        .map((prompt) => prompt.title)
        .reduce((a, b) => a.length >= b.length ? a : b);
    final places = BoardPlaces(
      size: const Size(390, 844),
      friends: 10,
      inset: 47,
    );
    await pumpSkinned(
      tester,
      BoardTitle(places: places, title: title, countdown: Countdown.held(48)),
    );
    final words = tester.widget<Text>(find.text(title));
    expect(words.maxLines, 2);
    expect(words.style!.fontSize, greaterThan(19.5));
    expect(
      tester.getSize(find.text(title)).height,
      lessThan(places.title.height),
    );
    await tester.pumpWidget(const SizedBox());
  });
}
