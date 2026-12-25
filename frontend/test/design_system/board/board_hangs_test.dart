import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_card.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_light.dart';
import 'package:midnight_village/design_system/board/board_sign.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';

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
      if (seat.id != selfIn(me)) expect(find.text(seat.name), findsOneWidget);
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
}
