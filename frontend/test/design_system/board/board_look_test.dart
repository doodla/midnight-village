import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_card.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_places.dart';
import 'package:midnight_village/design_system/board/board_sign.dart';
import 'package:midnight_village/design_system/board/board_title.dart';
import 'package:midnight_village/design_system/board/board_words.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

const _sizes = [
  Size(411, 915),
  Size(390, 844),
  Size(360, 640),
  Size(360, 560),
  Size(320, 568),
  Size(320, 454),
];

void main() {
  BoldHarness ten({double textScale = 1, bool offline = false}) => BoldHarness(
    tenLong(recordedMe('me_choose_prompt_seer')),
    hour: BoardHour.night,
    textScale: textScale,
    offline: offline,
  );

  BoardPlaces placesOf(WidgetTester tester) =>
      tester.widget<BoardTitle>(find.byType(BoardTitle)).places;

  double sizeOf(WidgetTester tester, Finder text) =>
      tester.widget<Text>(text).style!.fontSize!;

  for (final size in const [Size(411, 915), Size(320, 568)]) {
    testWidgets('a line that is lost writes nothing on the open card, on '
        '${size.width.round()}x${size.height.round()}', (tester) async {
      Future<List<int>> open({required bool offline}) async {
        final board = ten(offline: offline);
        await board.pump(tester, size: size);
        final finger = await tester.startGesture(
          tester.getCenter(find.byKey(BoldNight.ownKey)),
        );
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(HandCard.way);
        await tester.pump(const Duration(milliseconds: 50));
        final card = tester.getRect(find.byType(OwnFront)).deflate(8);
        if (offline) {
          final again = tester.getRect(find.text(BannerCopy.tryAgain));
          expect(card.overlaps(again), isTrue, reason: 'it lies under it');
        }
        final image = await screenshot(tester);
        final bytes = (await tester.runAsync(image.toByteData))!;
        final (wide, of) = (image.width, image.width / size.width);
        image.dispose();
        await finger.up();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpWidget(const SizedBox());
        return [
          for (var y = (card.top * of).ceil(); y < card.bottom * of; y++)
            ...bytes.buffer.asUint32List(
              (y * wide + (card.left * of).ceil()) * 4,
              (card.width * of).floor(),
            ),
        ];
      }

      final told = await open(offline: false);
      expect(told.toSet().length, greaterThan(20), reason: 'a card is seen');
      expect(listEquals(await open(offline: true), told), isTrue);
    });
  }

  for (final size in _sizes) {
    for (final scale in const [1.0, 2.0]) {
      final where =
          '${size.width.round()}x${size.height.round()}, text x$scale';

      testWidgets('"Try again" is written as the names are, on a paper that '
          'covers nothing, on $where', (tester) async {
        final board = ten(textScale: scale, offline: true);
        await board.pump(tester, size: size);
        final places = placesOf(tester);
        final words = find.text(BannerCopy.tryAgain);
        final name = findName('Wolfgang');
        expect(sizeOf(tester, words), sizeOf(tester, name));
        expect(
          sizeOf(tester, words),
          lessThan(places.title.size * places.title.scale),
        );

        final (:paper, :touch) = TryAgain.placeOn(
          places,
          SkinId.shadowPaper.skin,
          [
            for (var i = 0; i < 10; i++) ...[
              places.cardAt(i),
              places.signAt(i, places.planned(i)),
            ],
          ],
        );
        expect(tester.getRect(find.byType(TryAgain)), touch);
        final written = tester.getRect(words);
        expect(written.top, greaterThanOrEqualTo(paper.top - 0.5));
        expect(written.bottom, lessThanOrEqualTo(paper.bottom + 0.5));
        expect(paper.right, lessThan(places.bands.lamp.left));
        expect(paper.top, greaterThan(places.title.foot));
        final signs = find.byType(BoardSign);
        for (var i = 0; i < 10; i++) {
          expect(paper.overlaps(tester.getRect(signs.at(i))), isFalse);
          expect(paper.overlaps(places.cardAt(i)), isFalse);
        }
        await tester.pumpWidget(const SizedBox());
      });

      testWidgets('the open card says all that today\'s says, whole, on '
          '$where', (tester) async {
        final said = <bool, List<String>>{};
        for (final today in [true, false]) {
          final board = ten(textScale: scale)..today = today;
          await board.first(tester, size: size);
          await board.unpack(tester, away: today);
          if (today) {
            await tester.ensureVisible(find.byType(OwnNightCard));
            await tester.pumpAndSettle();
          }
          final finger = await tester.startGesture(
            tester.getCenter(
              today ? find.byType(OwnNightCard) : find.byKey(BoldNight.ownKey),
            ),
          );
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(milliseconds: 50));
          final words = find.descendant(
            of: find.byType(HeldFace),
            matching: find.byType(RichText),
          );
          said[today] = [
            for (final element in words.evaluate())
              (element.widget as RichText).text.toPlainText(),
          ];
          if (!today) {
            final open = tester.getRect(find.byType(OwnFront)).inflate(0.5);
            for (final element in words.evaluate()) {
              final text = element.renderObject! as RenderParagraph;
              expect(text.didExceedMaxLines, isFalse);
              final at = tester.getRect(
                find.byElementPredicate((other) => other == element),
              );
              expect(at.left, greaterThanOrEqualTo(open.left));
              expect(at.right, lessThanOrEqualTo(open.right));
            }
          }
          await finger.up();
          await tester.pump(const Duration(seconds: 1));
          await tester.pumpWidget(const SizedBox());
        }
        expect(said[true], contains(RoleCopy.tonight));
        expect(said[false], said[true]);
      });
    }
  }

  testWidgets('where "Center" has no room under the cards its paper stays '
      'away, and each center card is still read out', (tester) async {
    final handle = tester.ensureSemantics();
    await ten(textScale: 2).pump(tester, size: const Size(320, 568));
    expect(placesOf(tester).centerSign, isNull);
    expect(find.text(NightCopy.centerLabel), findsNothing);
    expect(find.byType(CenterSign), findsNWidgets(3));
    for (var i = 0; i < 3; i++) {
      expect(find.bySemanticsLabel(centerName(i)), findsOneWidget);
    }
    handle.dispose();
  });

  testWidgets('Left, Middle and Right are whole on their papers', (
    tester,
  ) async {
    for (final size in _sizes) {
      for (final text in const [1.0, 2.0]) {
        await ten(textScale: text).pump(tester, size: size);
        for (var i = 0; i < 3; i++) {
          final word = tester.getRect(find.text(centerName(i)));
          final paper = placesOf(tester).centerWords.at(i);
          expect(word.width, lessThanOrEqualTo(paper.width), reason: '$size');
          final said = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.text(centerName(i)),
              matching: find.byType(RichText),
            ),
          );
          expect(
            said.getMaxIntrinsicWidth(double.infinity),
            lessThan(paper.width),
            reason: '$size x$text',
          );
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('the title is written at 24 on a tall phone', (tester) async {
    final board = BoldHarness(
      tenLong(recordedMe('me_choose_prompt_robber')),
      hour: BoardHour.night,
    );
    await board.pump(tester);
    final title = find.descendant(
      of: find.byType(BoardTitle),
      matching: find.byType(Text),
    );
    expect(sizeOf(tester, title.first), 24);
  });

  testWidgets('no title is under 14 on a small phone', (tester) async {
    for (final role in const [
      'seer',
      'robber',
      'troublemaker',
      'drunk',
      'doppelganger_look',
      'werewolf_lone',
      'villager',
    ]) {
      for (final size in const [Size(320, 568), Size(360, 640)]) {
        await BoldHarness(
          tenLong(recordedMe('me_choose_prompt_$role')),
          hour: BoardHour.night,
        ).pump(tester, size: size);
        final title = find.descendant(
          of: find.byType(BoardTitle),
          matching: find.byType(Text),
        );
        expect(
          sizeOf(tester, title.first),
          greaterThanOrEqualTo(14),
          reason: '$role $size',
        );
        await tester.pumpWidget(const SizedBox());
        await away(tester);
      }
    }
  });

  test('the title\'s paper leaves the house tops free at every text size', () {
    for (final (size, inset) in const [
      (Size(411, 915), 0.0),
      (Size(390, 844), 0.0),
      (Size(375, 720), 44.0),
      (Size(375, 812), 44.0),
      (Size(390, 844), 47.0),
      (Size(393, 852), 59.0),
      (Size(412, 915), 24.0),
      (Size(360, 640), 0.0),
      (Size(320, 568), 0.0),
    ]) {
      for (final text in const [1.0, 1.3, 2.0]) {
        final places = BoardPlaces(
          size: size,
          friends: 10,
          textScale: text,
          inset: inset,
        );
        expect(
          places.title.foot,
          lessThanOrEqualTo(places.bands.down(places.shape.hills)),
          reason: '$size, text x$text',
        );
      }
    }
  });

  test('a name of more than 12 letters goes on two lines at its space', () {
    final skin = SkinId.shadowPaper.skin;
    final names = [
      'Emma Stone M', // 12
      'Rosalind Fairweather',
      'Maximiliananderssonn',
      'Jo',
    ];
    final lines = BoardName.linesOf(names, skin);
    expect([for (final name in lines) name.lines], [1, 2, 1, 1]);
    final longest = BoardName.longest(names, skin);
    final places = BoardPlaces(
      size: const Size(411, 915),
      friends: 5,
      longestName: longest.whole,
      longestLine: longest.line,
      written: lines,
    );
    final written = BoardName.of(names[1], skin, places.names);
    expect(written.written, 'Rosalind\nFairweather');
  });

  testWidgets('no dark corners stand behind a round sign, and the own one is '
      'dark on bone on the blue plate', (tester) async {
    final board = ten();
    await board.pump(tester, ratio: 2);
    await board.settle(tester);
    final image = await screenshot(tester);
    final data = (await tester.runAsync(image.toByteData))!;
    int lightAt(Offset at) {
      final (x, y) = ((at.dx * 2).round(), (at.dy * 2).round());
      final i = (y * image.width + x) * 4;
      return [0, 1, 2].fold(0, (sum, c) => sum + data.getUint8(i + c)) ~/ 3;
    }

    final tokens = find.byType(BoardToken);
    expect(tokens, findsNWidgets(10));
    for (var i = 0; i < 10; i++) {
      final token = tester.getRect(tokens.at(i));
      final own = tester.widget<BoardToken>(tokens.at(i)).own;
      for (final corner in [
        token.topLeft,
        token.topRight,
        token.bottomLeft,
        token.bottomRight,
      ]) {
        final light = lightAt(corner);
        if (own) {
          expect(light, inInclusiveRange(50, 110), reason: 'the blue plate');
        } else {
          expect(light, greaterThan(150), reason: 'token $i at $corner');
        }
      }
      final round = [
        for (var k = 0; k < 8; k++)
          lightAt(
            token.center +
                Offset.fromDirection(
                  k * math.pi / 4,
                  token.shortestSide / 2 - 2.5,
                ),
          ),
      ]..sort();
      expect(
        round[4],
        own ? greaterThan(180) : lessThan(130),
        reason: 'token $i',
      );
    }
    image.dispose();
    expect(find.byType(BoardGround), findsOneWidget);
  });
}
