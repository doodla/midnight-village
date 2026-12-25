import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart';
import 'package:midnight_village/features/game/presentation/end/end_marked_again.dart';
import 'package:midnight_village/features/game/presentation/end/end_night_foot.dart';

import '../../../helpers/end_board_plans.dart';
import '../../../helpers/end_board_pump.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/test_fonts.dart';
import '../../../helpers/truncated_text.dart';

// How the end board's foot gives the board's window a row back on a phone low
// for its text size (docs/specs/frontend/end-board.md, section 3, rule 9).

void main() {
  setUpAll(loadAppFonts);

  testWidgets('who starts the next game stands beside "What happened" on a '
      'phone low for its text, any name whole, and on its own row where it '
      'fits neither there nor between the buttons; the board gets the row', (
    tester,
  ) async {
    final happened = find.byType(NightScrap);
    final slip = find.byType(PaperSlip);
    Future<void> guest(Size size, double scale, String host) async {
      await tester.pumpWidget(const SizedBox());
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await pumpEndBoardOn(
        tester,
        recordedResults('results_tanner'),
        viewer: 1,
        scale: scale,
        host: false,
        hostName: host,
      );
    }

    final windows = <double>{};
    for (final host in [
      'Ana',
      'Christopher',
      'Maximilian Alexander',
      'Bartholomewsonington',
    ]) {
      await guest(endShort, 1.6, host);
      final (scrap, said) = (tester.getRect(happened), tester.getRect(slip));
      expect(said.left, greaterThan(scrap.right), reason: host);
      expect(said.right, 360 - Space.sm, reason: host);
      expect((said.center.dy - scrap.center.dy).abs(), lessThan(1));
      expect(
        said.bottom,
        lessThan(tester.getRect(find.byType(PrimaryButton)).top),
      );
      expect(truncatedText(tester), isEmpty, reason: host);
      final words = tester.widget<Text>(
        find.descendant(of: slip, matching: find.byType(Text)),
      );
      expect(
        words.style!.fontSize! * 1.6,
        greaterThanOrEqualTo(ReadingFloor.act),
        reason: host,
      );
      expect(
        tester.getSize(find.widgetWithText(PaperScrap, 'What\nhappened')),
        isA<Size>().having((s) => s.height, 'height', greaterThan(47.9)),
      );
      windows.add(tester.getSize(find.byType(EndBoardWindow)).height);
      expect(tester.takeException(), isNull, reason: host);
    }
    expect(windows, hasLength(1));

    for (final (size, scale) in [(endShort, 1.3), (endPhone, 1.6)]) {
      await guest(size, scale, 'Ana');
      expect(
        tester.getRect(slip).top,
        greaterThan(tester.getRect(happened).bottom),
        reason: '$size x$scale',
      );
    }
  });

  for (final still in [false, true]) {
    final how = still ? 'at once with reduced motion' : 'smoothly';
    testWidgets('once the host has started a new game "Play again" takes the '
        'room of who starts the next one, $how: to the left alone, its words '
        'whole and a tap on it taken all the way', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final (size, marked) in [
        (endPhone, false),
        (endPhone, true),
        (endShort, false),
      ]) {
        final why = '$size, marked $marked';
        tester.view.physicalSize = size;
        final again = marked
            ? find.byType(MarkedAgain)
            : find.byType(PrimaryButton);
        final ben = outcomeOf(recordedResults('results')).seats[1].id;
        const frame = Duration(milliseconds: 16);
        var taps = 0;
        Future<void> guest({required bool newGame}) => pumpEndBoardOn(
          tester,
          recordedResults('results'),
          viewer: 1,
          host: false,
          marks: marked ? EndMarks(again: {ben}) : EndMarks.none,
          newGame: newGame,
          onMark: () => taps++,
          reduceMotion: still,
        );
        (Rect, Rect) stays() => (
          tester.getRect(find.byType(EndBoardWindow)),
          tester.getRect(find.widgetWithText(PaperScrap, 'Leave')),
        );
        Future<void> starts() async {
          await tester.pumpWidget(const SizedBox());
          await guest(newGame: false);
        }

        await starts();
        final (narrow, before) = (tester.getRect(again), stays());
        final wide = before.$2.right + Space.md;
        expect(narrow.left, greaterThan(wide + Space.xxl), reason: why);

        await guest(newGame: true);
        final lefts = [narrow.left];
        for (var i = 0; i < 30; i++) {
          final at = tester.getRect(again);
          expect(
            (at.top, at.right, at.bottom),
            (narrow.top, narrow.right, narrow.bottom),
            reason: why,
          );
          expect(stays(), before, reason: why);
          expect(at.left, lessThanOrEqualTo(lefts.last), reason: why);
          expect(truncatedText(tester), isEmpty, reason: why);
          expect(tester.takeException(), isNull, reason: why);
          lefts.add(at.left);
          await tester.pump(frame);
        }
        expect(lefts.last, closeTo(wide, 0.01), reason: why);
        final between = lefts.toSet().length - 2;
        expect(between, still ? 0 : greaterThan(4), reason: why);

        for (var i = 0; i < 20; i++) {
          await starts();
          await guest(newGame: true);
          for (var j = 0; j < i; j++) {
            await tester.pump(frame);
          }
          taps = 0;
          await pressAtLikeAFinger(
            tester,
            tester.getRect(again).centerLeft + const Offset(4, 0),
          );
          expect(taps, 1, reason: '$why, a tap $i frames on');
        }
      }
    });
  }

  testWidgets('three long middle cards at large text stay on one line, whole '
      'on the screen and still large, and the button stays with them', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final size in const [
      Size(320, 568),
      Size(320, 852),
      Size(360, 640),
      Size(393, 852),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(const SizedBox());
      await pumpEndBoardOn(
        tester,
        recordedResults('results_werewolves_win'),
        scale: 2,
      );
      expect(tester.takeException(), isNull, reason: '$size');
      final cards = find.descendant(
        of: find.byType(EndFootBand),
        matching: find.byType(BoardCard),
      );
      final all = [
        for (final card in cards.evaluate())
          tester.getRect(find.byWidget(card.widget)),
      ];
      // The player's own line comes first, the middle last.
      final middle = all.sublist(all.length - 3);
      for (final card in middle) {
        expect(card.left, greaterThanOrEqualTo(0), reason: '$size');
        expect(card.right, lessThanOrEqualTo(size.width), reason: '$size');
        expect(card.top, closeTo(middle.first.top, 3), reason: '$size');
      }
      final word = find.descendant(
        of: cards.last,
        matching: find.byType(RichText),
      );
      final box = tester.renderObject<RenderParagraph>(word.last);
      final drawn = tester.getRect(word.last).height / box.size.height;
      expect(
        box.textScaler.scale(box.text.style!.fontSize!) * drawn,
        greaterThan(ReadingFloor.act),
        reason: '$size',
      );
      expect(
        tester.getRect(find.byType(PrimaryButton)).bottom,
        lessThanOrEqualTo(size.height),
        reason: '$size',
      );
    }
  });
}
