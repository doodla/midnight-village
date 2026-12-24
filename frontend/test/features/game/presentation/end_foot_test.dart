import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart';
import 'package:midnight_village/features/game/presentation/end/end_night_foot.dart';

import '../../../helpers/end_board_plans.dart';
import '../../../helpers/end_board_pump.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/test_fonts.dart';
import '../../../helpers/truncated_text.dart';

// How the end board's foot gives the board's window a row back on a phone low
// for its text size (docs/specs/frontend/end-board.md, section 3, rule 9).

void main() {
  setUpAll(loadAppFonts);

  testWidgets('who starts the next game stands beside "What happened" on a '
      'phone low for its text, any name whole, and on its own row elsewhere; '
      'the board gets the row', (tester) async {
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

  testWidgets('three long middle cards at large text stay on the screen: the '
      'last goes to a second line', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final width in [320.0, 360.0, 393.0]) {
      tester.view.physicalSize = Size(width, 852);
      await tester.pumpWidget(const SizedBox());
      await pumpEndBoardOn(
        tester,
        recordedResults('results_werewolves_win'),
        scale: 2,
      );
      expect(tester.takeException(), isNull, reason: '$width');
      final cards = find.descendant(
        of: find.byType(EndFootBand),
        matching: find.byType(BoardCard),
      );
      final middle = [
        for (final card in cards.evaluate())
          tester.getRect(find.byWidget(card.widget)),
      ];
      expect(middle.length, greaterThanOrEqualTo(3));
      for (final card in middle) {
        expect(card.left, greaterThanOrEqualTo(0), reason: '$width');
        expect(card.right, lessThanOrEqualTo(width), reason: '$width');
      }
    }
  });
}
