import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_card.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_light.dart';
import 'package:midnight_village/design_system/board/board_title.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/primitives/hanging_lantern.dart';

import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

/// A picture whose request never answers: it is not lost, so nobody asks again.
/// The board does without it for as long as that takes.
void main() {
  Map<String, dynamic> seer() => recordedMe('me_choose_prompt_seer');

  /// The title, the clock, every name and the own card are there to be seen.
  void playable(WidgetTester tester, Map<String, dynamic> me) {
    expect(find.byType(BoardTitle), findsOneWidget);
    expect(find.textContaining('14'), findsOneWidget, reason: 'the clock');
    expect(find.byKey(BoldNight.ownKey), findsOneWidget);
    expect(find.byType(HandCard), findsOneWidget);
    for (final seat in NightSeat.seatsOf(me)) {
      if (seat.id != selfIn(me)) expect(findName(seat.name), findsOneWidget);
    }
  }

  /// Time goes by, and all that is not held back is read.
  Future<void> goesBy(WidgetTester tester, BoldHarness board) async {
    for (var i = 0; i < 5; i++) {
      await board.landed(tester);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }

  BoardLight light(WidgetTester tester) =>
      tester.widget(find.byType(BoardLight));

  testWidgets('what needs no picture is there from the first frame', (
    tester,
  ) async {
    final me = seer();
    final board = BoldHarness(me)..asked.late = '/skins/';
    await board.first(tester);
    playable(tester, me);
    expect(find.byType(BoardLight), findsNothing);
    board.asked.letCome();
    await board.unpack(tester);
  });

  for (final (hangs, night) in const [
    ('board/front_80x100', true),
    ('board/moon_80x100', true),
    ('board/own_', true),
    ('board/sign_100x30', true),
    ('board/title_', true),
    ('/tokens/', true),
    ('/roles/seer', true),
    ('board/moon.', true),
    ('board/dusk_411x915', true),
    ('board/roofs_dusk_411x915', true),
    ('board/lamp_dusk', true),
    ('board/night_411x915', false),
    ('board/roofs_night_411x915', false),
    ('board/lamp_night', false),
  ]) {
    testWidgets('$hangs never answers: the night is played without it'
        '${night ? '' : ', in the light there is'}, and it takes its place '
        'when it comes', (tester) async {
      final me = seer();
      final board = BoldHarness(me)..asked.late = hangs;
      await board.pump(tester);
      playable(tester, me);
      await goesBy(tester, board);
      expect(board.asked.waiting, greaterThan(0));
      playable(tester, me);
      expect(light(tester).now.plate, isNotNull, reason: 'no dark screen');
      expect(board.stills > 0, night, reason: 'the night stands');

      final hand = tester.getRect(find.byKey(BoldNight.ownKey));
      final finger = await tester.startGesture(hand.center);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CardFront), findsOneWidget);
      await finger.up();
      await tester.pump(const Duration(seconds: 1));

      board.asked.letCome();
      await goesBy(tester, board);
      expect(tester.getRect(find.byKey(BoldNight.ownKey)), hand);
      expect(light(tester).now.all, everyElement(isNotNull));
      expect(board.stills, greaterThan(0));
      expect(
        tester.widget<BoardGround>(find.byType(BoardGround)).hour,
        BoardHour.night,
      );
      expect(
        tester
            .widgetList<PieceImage>(find.byType(PieceImage))
            .where((piece) => piece.image == null),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in const [Size(411, 915), Size(360, 640), Size(320, 568)]) {
    testWidgets('${size.width.toInt()} wide, the painting never answers: the '
        'lantern drawn for it is under the clock and the open card, and says '
        'nothing aloud', (tester) async {
      final handle = tester.ensureSemantics();
      final board = BoldHarness(seer())..asked.late = 'board/dusk_';
      await board.first(tester, size: size);
      await board.landed(tester);
      final finger = await tester.startGesture(
        tester.getCenter(find.byKey(BoldNight.ownKey)),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(CardFront), findsOneWidget);
      expect(find.byType(HangingLantern), findsOneWidget);
      int order(Finder of) =>
          tester.allElements.toList().indexOf(of.evaluate().first);
      for (final part in [find.byType(BoardTitle), find.byType(CardFront)]) {
        expect(order(find.byType(HangingLantern)), lessThan(order(part)));
      }
      expect(find.bySemanticsLabel(SpokenCopy.working), findsNothing);
      await finger.up();
      board.asked.letCome();
      await board.unpack(tester);
      expect(find.byType(HangingLantern), findsNothing);
      handle.dispose();
    });
  }

  testWidgets('the phone is turned and a picture of the new shape never '
      'answers: the night falls all the same', (tester) async {
    final board = BoldHarness(seer(), hour: BoardHour.dusk);
    await board.pump(tester);
    await board.settle(tester);
    board.asked.late = 'board/roofs_dusk_360x640';
    tester.view.physicalSize = const Size(360, 640);
    await tester.pump();
    await board.tell(tester, () => board.hour = BoardHour.night);
    await goesBy(tester, board);
    expect(
      tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<MoonWay>()
          .single
          .to,
      BoardHour.night,
    );
    expect(light(tester).now.all, everyElement(isNotNull));
    expect(light(tester).now.plate!.width, 720);
    board.asked.letCome();
    await board.unpack(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the phone is turned in the night and the painting of the new '
      'shape is slow: the old one stays until it comes', (tester) async {
    final board = BoldHarness(seer());
    await board.pump(tester);
    await board.settle(tester);
    board.asked.late = 'board/night_360x640';
    tester.view.physicalSize = const Size(360, 640);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await board.landed(tester);
      expect(light(tester).now.plate?.width, 822, reason: '$i');
    }
    board.asked.letCome();
    await board.unpack(tester);
    expect(light(tester).now.plate!.width, 720);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the night is still to come, the first painting hangs and the '
      'phone is turned: the lantern goes as the new painting is in', (
    tester,
  ) async {
    final board = BoldHarness(seer(), waiting: true, hour: BoardHour.dusk)
      ..asked.late = 'board/dusk_411x915';
    await board.first(tester);
    await goesBy(tester, board);
    expect(find.byType(HangingLantern), findsOneWidget);
    tester.view.physicalSize = const Size(360, 640);
    await goesBy(tester, board);
    expect(light(tester).now.plate!.width, 720);
    expect(find.byType(HangingLantern), findsNothing);
    board.asked.letCome();
    await board.landed(tester);
    expect(tester.takeException(), isNull);
  });
}
