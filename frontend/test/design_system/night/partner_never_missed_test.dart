import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/design_system/teach/lifted_edge.dart';

import '../../helpers/finger.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'board_harness.dart';

/// Nobody reads "Nothing to do" while a partner is still unseen (24 December
/// 2026: in four games no pair of Werewolves found each other in time), and a
/// tap on the own card is never dead.

Finder get _own => find.byType(OwnNightCard);
Finder get _nothing => find.text(NightCopy.nothingToDo).hitTestable();

BoardHarness _windowOne() => BoardHarness(
  recordedMe('me_choose_prompt_window1_sleeper'),
  learned: Cue.values.toSet(),
);

Future<void> _lookAndCover(WidgetTester tester) async {
  await pressLikeAFinger(tester, _own);
  await tester.pump();
  await tester.pump();
  expect(find.byType(HeldFace), findsOneWidget);
  await pressAtLikeAFinger(tester, const Offset(10, 300));
  await tester.pump();
  await tester.pump();
  expect(find.byType(HeldFace), findsNothing);
}

/// Whether the own card's edge is off the table within [time].
Future<bool> _lifts(
  WidgetTester tester, [
  Duration time = const Duration(milliseconds: 400),
]) async {
  await tester.pump(time);
  final edge = find
      .descendant(of: _own, matching: find.byType(LiftedEdge))
      .first;
  final content = tester.widget<LiftedEdge>(edge).child;
  final drawn = tester.renderObject(
    find.descendant(of: edge, matching: find.byWidget(content)),
  );
  return drawn.getTransformTo(tester.renderObject(edge)).entry(2, 1).abs() >
      0.1;
}

void main() {
  for (final role in ['werewolf_pack', 'mason', 'minion', 'villager']) {
    testWidgets('$role: a look while the Doppelganger is awake does not count: '
        'told who is with them, they are asked', (tester) async {
      final board = _windowOne();
      await board.pump(tester);
      expect(find.byType(WaitingMark).hitTestable(), findsOneWidget);
      await _lookAndCover(tester);
      expect(find.byType(WaitingMark).hitTestable(), findsOneWidget);
      expect(_nothing, findsNothing);

      board.show(recordedMe('me_choose_prompt_$role'));
      await tester.pumpWidget(board.build());
      await tester.pump();
      expect(button(tester), (TalkCopy.myNight, ButtonPhase.ready));
      expect(_nothing, findsNothing);
      // The card asks too, though this board was at rest long before.
      await tester.pump(LiftedEdge.first);
      await tester.pump();
      expect(await _lifts(tester), isTrue);
      await tester.pump(const Duration(seconds: 1));

      await _lookAndCover(tester);
      expect(button(tester), (NightCopy.nothingToDo, ButtonPhase.done));
    });
  }

  testWidgets('the hourglass stands where the button will, as tall, and says '
      '"Wait"', (tester) async {
    final semantics = tester.ensureSemantics();
    final board = _windowOne();
    await board.pump(tester);
    expect(find.bySemanticsLabel(SpokenCopy.wait), findsOneWidget);
    expect(find.bySemanticsLabel(NightCopy.nothingToDo), findsNothing);
    final you = tester.getRect(_own);
    board.show(recordedMe('me_choose_prompt_mason'));
    await tester.pumpWidget(board.build());
    await tester.pump();
    expect(tester.getRect(_own), you);
    semantics.dispose();
  });

  testWidgets('a tap on the hourglass lifts the own card, and opens nothing', (
    tester,
  ) async {
    await _windowOne().pump(tester);
    int lifts() => tester
        .widgetList<LiftedEdge>(find.byType(LiftedEdge))
        .fold(0, (most, edge) => edge.lifts > most ? edge.lifts : most);
    final before = lifts();
    await pressLikeAFinger(tester, find.byType(WaitingMark));
    await tester.pump();
    expect(lifts(), before + 1);
    expect(find.byType(HeldFace), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('who has chosen: a tap on the own card opens it, and it covers '
      'again', (tester) async {
    await BoardHarness(
      recordedMe('me_choose_chosen'),
      learned: Cue.values.toSet(),
    ).pump(tester);
    await _lookAndCover(tester);
    expect(button(tester), (NightCopy.chosen, ButtonPhase.done));
    await pressLikeAFinger(tester, _own);
    await tester.pump();
    await tester.pump(const Duration(seconds: 16));
    await tester.pump();
    expect(find.byType(HeldFace), findsNothing, reason: 'by itself');
  });

  testWidgets('a tap just as the card covered itself does not open it again', (
    tester,
  ) async {
    await BoardHarness(
      recordedMe('me_choose_prompt_mason'),
      learned: Cue.values.toSet(),
    ).pump(tester);
    await pressLikeAFinger(tester, _own);
    await tester.pump();
    for (
      var i = 0;
      i < 200 && find.byType(HeldFace).evaluate().isNotEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(HeldFace), findsNothing);
    await pressLikeAFinger(tester, _own);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(HeldFace), findsNothing);
    await pressLikeAFinger(tester, _own);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(HeldFace), findsOneWidget, reason: 'open at will');
    await tester.pump(const Duration(seconds: 16));
  });
}
