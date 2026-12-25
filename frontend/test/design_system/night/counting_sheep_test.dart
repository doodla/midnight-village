import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/counting_sheep.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

import '../../helpers/component_sheet.dart';
import '../../helpers/finger.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'board_harness.dart';
import 'sheep_harness.dart';

/// The phones told who is with them: asked "Who's with you?" until they look.
const _told = ['werewolf_pack', 'mason', 'minion'];

Map<String, dynamic> _toldMe(String role) =>
    recordedMe('me_choose_prompt_$role');

/// Every second point of [place] belongs to no tap but the sheep's own: no
/// card's, no name's.
void _expectNoTapOver(Rect place) {
  for (final point in pointsOver(place)) {
    expect(
      tapOwnerAt(point),
      anyOf(isNull, isA<CountingSheep>()),
      reason: 'a tap at $point',
    );
  }
}

RenderObject _drawn(WidgetTester tester) => tester.renderObject(
  find.descendant(
    of: find.byType(CountingSheep),
    matching: find.byType(CustomPaint),
  ),
);

void main() {
  for (final count in const [5, 10]) {
    for (final size in const [Size(360, 640), Size(411, 915)]) {
      for (final scale in const [1.0, 1.3, 1.6]) {
        final table =
            '$count players, ${size.width.toInt()} wide, text x$scale';

        testWidgets('the sheep stands in the same place whatever a phone is '
            'asked, under no tap of a card or a name: $table', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final seen = <String, List<Rect>>{};
          final phones = {
            for (final viewer in Viewer.values) viewer.name: viewer.nightMe,
            for (final role in _told) role: _toldMe(role),
          };
          for (final MapEntry(key: name, value: me) in phones.entries) {
            await pumpTable(tester, tableAt(me, count), size);
            expect(find.byType(FaceDownCard), findsNWidgets(count + 3));
            if (_told.contains(name)) {
              expect(button(tester).$1, NightCopy.whoIsWithYou);
            }
            seen[name] = sheepPlaces(tester);
            seen[name]!.forEach(_expectNoTapOver);
          }
          await pumpTable(
            tester,
            tableAt(Viewer.robber.nightMe, count),
            size,
            secondsLeft: 0,
          );
          seen['a board kept past its window'] = sheepPlaces(tester);
          expect(
            seen.values.map((places) => '$places').toSet(),
            hasLength(1),
            reason: '$seen',
          );
        });

        testWidgets('the sheep stays where it stands from choosing to chosen: '
            '$table', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await pumpTable(tester, tableAt(Viewer.robber.nightMe, count), size);
          final choosing = sheepPlaces(tester);
          await tapCard(tester, tenNames[1].$1);
          await tester.pump(const Duration(seconds: 1));
          expect(sheepPlaces(tester), choosing);
          await pressLikeAFinger(tester, find.byType(PrimaryButton));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(find.text(NightCopy.chosen), findsOneWidget);
          expect(sheepPlaces(tester), choosing);
        });

        testWidgets('the sheep stays where it stands from the wait to "Who\'s '
            'with you?" to nothing to do: $table', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final board = await pumpTable(
            tester,
            tableAt(Viewer.windowOneSleeper.nightMe, count),
            size,
          );
          final waiting = sheepPlaces(tester);
          board.show(tableAt(_toldMe('mason'), count));
          await tester.pumpWidget(board.build());
          await tester.pump(const Duration(seconds: 1));
          expect(button(tester).$1, NightCopy.whoIsWithYou);
          expect(sheepPlaces(tester), waiting);
          await pressLikeAFinger(tester, find.byType(PrimaryButton));
          await tester.pump(const Duration(seconds: 1));
          expect(find.byType(HeldFace), findsOneWidget);
          expect(sheepPlaces(tester), waiting);
          await pressAtLikeAFinger(tester, const Offset(10, 300));
          await tester.pump(const Duration(seconds: 1));
          expect(button(tester).$1, NightCopy.nothingToDo);
          expect(sheepPlaces(tester), waiting);
        });
      }
    }
  }

  testWidgets('every card, name, tag and "or" is drawn over the sheep', (
    tester,
  ) async {
    await BoardHarness.of(Viewer.seer, dress: Dress.paper).pump(tester);
    final drawn = tester.allElements.toList();
    final sheep = drawn.indexWhere((e) => e.widget is CountingSheep);
    for (final over in [
      find.byType(FaceDownCard),
      find.text(NightCopy.seerOr),
      find.text(ben.name),
    ]) {
      expect(over, findsWidgets);
      for (final element in over.evaluate()) {
        expect(drawn.indexOf(element), greaterThan(sheep));
      }
    }
  });

  testWidgets('with the own card open the sheep stays put under it and takes '
      'no touch', (tester) async {
    await BoardHarness.of(Viewer.seer, dress: Dress.paper).pump(tester);
    final before = sheepPlaces(tester);
    final finger = await holdDown(tester, find.byType(OwnNightCard));
    await tester.pump(const Duration(seconds: 1));
    expect(sheepPlaces(tester), before);
    for (final place in before) {
      final hit = tester.hitTestOnBinding(place.center);
      expect(
        hit.path.map((entry) => entry.target),
        isNot(contains(_drawn(tester))),
      );
    }
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a plain night has no paper to stand on, so no sheep', (
    tester,
  ) async {
    await BoardHarness.of(Viewer.seer).pump(tester);
    expect(find.byType(CountingSheep), findsNothing);
  });
}
