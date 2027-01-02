import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_card.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/board_light.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_sign.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/primitives/asked_again.dart';

import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

/// A picture that does not come at its first asking, or comes late: the board
/// does without it and asks again until it is there.
void main() {
  setUp(() {
    final loud = AskedAgain.debugOnError;
    AskedAgain.debugOnError = null;
    addTearDown(() => AskedAgain.debugOnError = loud);
  });

  Map<String, dynamic> seer() => recordedMe('me_choose_prompt_seer');

  int friends(Map<String, dynamic> me) => (me['players'] as List).length;

  /// Everyone's card and sign and their names, and the center's: drawn whether
  /// or not a picture of them is here.
  void hangsWhole(WidgetTester tester, Map<String, dynamic> me) {
    final signs = tester.widgetList<BoardSign>(find.byType(BoardSign));
    expect(signs, hasLength(friends(me)));
    expect(find.byType(CenterSign), findsOneWidget);
    expect(find.byKey(BoldNight.ownKey), findsOneWidget);
    for (final seat in NightSeat.seatsOf(me)) {
      if (seat.id != selfIn(me)) expect(findName(seat.name), findsOneWidget);
    }
  }

  /// What is on the screen without its picture.
  int without(WidgetTester tester) =>
      tester
          .widgetList<RawImage>(find.byType(RawImage))
          .where((image) => image.image == null)
          .length +
      tester
          .widgetList<PieceImage>(find.byType(PieceImage))
          .where((piece) => piece.image == null)
          .length +
      tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .where(
            (paint) => switch (paint.painter) {
              TokenDisc(:final picture) => picture == null,
              PlatePainter(:final image) => image == null,
              _ => false,
            },
          )
          .length;

  for (final lost in const [
    'board/front_80x100',
    'board/moon_80x100',
    'board/own_',
    'board/sign_100x30',
    'board/dusk_411x915',
    'board/roofs_dusk_411x915',
    'board/night_411x915',
    'board/roofs_night_411x915',
    'board/moon.',
    'board/lamp_dusk',
    'board/lamp_night',
    'board/title_',
    '/tokens/',
    '/roles/seer',
  ]) {
    for (final losses in const [1, 3]) {
      testWidgets('$lost lost ${losses == 1 ? 'once' : '$losses times'}: the '
          'board comes up without it, and it takes its place', (tester) async {
        final me = seer();
        final board = BoldHarness(me, lost: lost, losses: losses);
        await board.pump(tester);
        hangsWhole(tester, me);
        final firstAsked = board.asked.askedAgain;

        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(seconds: 2));
          await board.unpack(tester);
        }
        await board.settle(tester);
        expect(board.asked.losses, isNegative, reason: 'it was lost');
        expect(board.asked.askedAgain, greaterThan(firstAsked));
        hangsWhole(tester, me);
        expect(without(tester), 0);
        final light = tester.widget<BoardLight>(find.byType(BoardLight));
        expect(light.now.all, everyElement(isNotNull));
        expect(
          tester.widget<BoardGround>(find.byType(BoardGround)).hour,
          BoardHour.night,
        );
        expect(board.stills, greaterThan(0));
        final asked = board.asked.askedAgain;
        await tester.pump(const Duration(minutes: 1));
        expect(board.asked.askedAgain, asked, reason: 'then no more');
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a slow token holds nothing back: the cards hang, the night '
      'comes, and the token appears on its sign', (tester) async {
    final me = seer();
    final board = BoldHarness(me)..asked.late = '/tokens/';
    await board.pump(tester);
    hangsWhole(tester, me);
    expect(board.asked.waiting, greaterThan(0));
    await board.settle(tester);
    expect(
      tester.widget<BoardGround>(find.byType(BoardGround)).hour,
      BoardHour.night,
    );
    expect(without(tester), friends(me));
    final signs = [
      for (final sign in find.byType(BoardSign).evaluate())
        tester.getRect(find.byWidget(sign.widget)),
    ];

    board.asked.letCome();
    await board.unpack(tester);
    expect(without(tester), 0);
    expect([
      for (final sign in find.byType(BoardSign).evaluate())
        tester.getRect(find.byWidget(sign.widget)),
    ], signs);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a friend more: their card and sign hang at once, their token '
      'when it is in', (tester) async {
    final me = tenLong(seer());
    final nine = {...me, 'players': (me['players'] as List).take(9).toList()};
    final board = BoldHarness(nine, hour: BoardHour.night);
    await board.pump(tester);
    hangsWhole(tester, nine);
    expect(without(tester), 0);

    final title = tester.state(find.byType(PieceAsset));
    board.me = me;
    await tester.pumpWidget(board.build());
    expect(tester.takeException(), isNull);
    expect(tester.state(find.byType(PieceAsset)), same(title));
    hangsWhole(tester, me);
    expect(without(tester), 1);
    await board.unpack(tester);
    hangsWhole(tester, me);
    expect(without(tester), 0);
  });

  testWidgets('a board that goes while a picture is lost asks for it no more', (
    tester,
  ) async {
    final board = BoldHarness(seer(), lost: '/night_', losses: 1000);
    await board.pump(tester);
    await tester.pumpWidget(const SizedBox());
    final asked = board.asked.askedAgain;
    await tester.pump(const Duration(minutes: 1));
    expect(board.asked.askedAgain, asked);
    expect(tester.takeException(), isNull);
  });
}
