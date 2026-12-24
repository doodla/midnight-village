import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_card.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/faces/reading_time.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_board.dart'
    show BoardKeep;
import 'package:flutter/widgets.dart';

import '../../helpers/finger.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

Map<String, dynamic> _seer() => tenLong(recordedMe('me_choose_prompt_seer'));

final _own = find.byKey(BoldNight.ownKey);
final _front = find.byType(CardFront);

FaceContent _face(Map<String, dynamic> me) =>
    NightReport.fromMe(me).you(ChoosePrompt.fromMe(me));

void main() {
  testWidgets('dusk, then night, then nothing runs', (tester) async {
    final board = BoldHarness(_seer());
    await board.pump(tester);
    await board.settle(tester);
    await board.unpack(tester);
    expect(board.stills, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('reduced motion: the night comes in one step', (tester) async {
    final board = BoldHarness(_seer(), still: true);
    await board.pump(tester);
    await board.unpack(tester);
    expect(board.stills, 1);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('a hold opens the own card, and only while held', (tester) async {
    final board = BoldHarness(_seer(), hour: BoardHour.night);
    await board.pump(tester);
    expect(_front, findsNothing);
    final finger = await tester.startGesture(tester.getCenter(_own));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 20));
    expect(_front, findsOneWidget);
    await finger.up();
    await tester.pumpAndSettle();
    expect(_front, findsNothing);
    expect(board.sent, isEmpty);
  });

  testWidgets('a tap opens it for its reading time, then it goes by itself', (
    tester,
  ) async {
    final board = BoldHarness(_seer(), hour: BoardHour.night);
    await board.pump(tester);
    await pressLikeAFinger(tester, _own);
    await tester.pump();
    await tester.pump(HandCard.way);
    expect(_front, findsOneWidget);
    final reads = _face(board.me).readingTime(TextScaler.noScaling);
    await tester.pump(reads - const Duration(milliseconds: 50));
    expect(_front, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(_front, findsNothing);
  });

  testWidgets('a covered board says no role', (tester) async {
    final handle = tester.ensureSemantics();
    final board = BoldHarness(_seer(), hour: BoardHour.night);
    await board.pump(tester);
    for (final word in ['Seer', 'Werewolf', 'Villager']) {
      expect(find.bySemanticsLabel(RegExp(word)), findsNothing);
      expect(find.text(word), findsNothing);
    }
    expect(find.bySemanticsLabel(RegExp(NightCopy.you)), findsWidgets);
    handle.dispose();
  });

  testWidgets('the Drunk is shown the Drunk', (tester) async {
    final board = BoldHarness(
      recordedMe('me_choose_prompt_drunk'),
      hour: BoardHour.night,
    );
    await board.pump(tester);
    final finger = await tester.startGesture(tester.getCenter(_own));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(HandCard.way);
    expect(find.text('Drunk'), findsOneWidget);
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('the app put away takes the card with it', (tester) async {
    final board = BoldHarness(_seer(), hour: BoardHour.night);
    await board.pump(tester);
    await pressLikeAFinger(tester, _own);
    await tester.pump();
    await tester.pump(HandCard.way);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(_front, findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('no hour, prompt or tap keeps the board by itself', (
    tester,
  ) async {
    final board = BoldHarness(_seer(), hour: BoardHour.night);
    await board.pump(tester);
    await pressLikeAFinger(tester, _own);
    await tester.pumpAndSettle();
    expect(board.keeps.where((keep) => keep == BoardKeep.open), isEmpty);
  });
}
