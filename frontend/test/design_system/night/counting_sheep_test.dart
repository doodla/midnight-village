import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/counting_sheep.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

import '../../helpers/component_sheet.dart';
import '../../helpers/finger.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'board_harness.dart';

/// Where the sheep is drawn standing at each of its two ends, down to the
/// papers' top edge (its feet are in their tears).
List<Rect> _places(WidgetTester tester) {
  final sheep = tester.widget<CountingSheep>(find.byType(CountingSheep));
  final origin = tester.getTopLeft(find.byType(CountingSheep));
  final width = CountingSheep.widthFor(sheep.height);
  return [
    for (final feet in [sheep.ends.$1, sheep.ends.$2])
      Rect.fromLTRB(
        origin.dx + feet.dx - width / 2,
        origin.dy + feet.dy - sheep.height,
        origin.dx + feet.dx + width / 2,
        origin.dy,
      ),
  ];
}

/// The phones told who is with them: asked "Who's with you?" until they look.
const _told = ['werewolf_pack', 'mason', 'minion'];

Map<String, dynamic> _toldMe(String role) =>
    recordedMe('me_choose_prompt_$role');

/// [me]'s phone at one table of [count], the same people in the same seats
/// whoever looks: only what the phone is asked differs.
Map<String, dynamic> _at(Map<String, dynamic> me, int count) {
  final self = selfIn(me);
  final others = [
    for (final seat in NightSeat.seatsOf(me))
      if (seat.id != self) seat.name,
  ];
  tableOf(
    me,
    leave: others.skip(count - 1).toSet(),
    add: math.max(0, count - 1 - others.length),
  );
  final players = (me['players'] as List).cast<Map<String, dynamic>>();
  final you = players.indexWhere((p) => p['player_id'] == self);
  final turned = [...players.skip(you), ...players.take(you)];
  for (final (seat, player) in turned.indexed) {
    final (name, token) = tenNames[seat];
    player['seat'] = seat;
    player['display_name'] = name;
    player['token'] = token.name;
  }
  me['players'] = turned;
  return me;
}

Future<BoardHarness> _pump(
  WidgetTester tester,
  Map<String, dynamic> me,
  Size size, {
  int secondsLeft = 14,
}) async {
  final board = BoardHarness(me, dress: Dress.paper, secondsLeft: secondsLeft);
  await board.pump(tester);
  tester.view.physicalSize = size;
  await tester.pump();
  return board;
}

/// Every second point of [place] belongs to no tap: no card's, no name's.
void _expectNoTapOver(Rect place) {
  for (var x = place.left; x <= place.right; x += 2) {
    for (var y = place.top; y < place.bottom; y += 2) {
      expect(tapTakerAt(Offset(x, y)), isNull, reason: 'a tap at $x, $y');
    }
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
            await _pump(tester, _at(me, count), size);
            expect(find.byType(FaceDownCard), findsNWidgets(count + 3));
            if (_told.contains(name)) {
              expect(button(tester).$1, NightCopy.whoIsWithYou);
            }
            seen[name] = _places(tester);
            seen[name]!.forEach(_expectNoTapOver);
          }
          await _pump(
            tester,
            _at(Viewer.robber.nightMe, count),
            size,
            secondsLeft: 0,
          );
          seen['a board kept past its window'] = _places(tester);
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
          await _pump(tester, _at(Viewer.robber.nightMe, count), size);
          final choosing = _places(tester);
          await tapCard(tester, tenNames[1].$1);
          await tester.pump(const Duration(seconds: 1));
          expect(_places(tester), choosing);
          await pressLikeAFinger(tester, find.byType(PrimaryButton));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(find.text(NightCopy.chosen), findsOneWidget);
          expect(_places(tester), choosing);
        });

        testWidgets('the sheep stays where it stands from the wait to "Who\'s '
            'with you?" to nothing to do: $table', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final board = await _pump(
            tester,
            _at(Viewer.windowOneSleeper.nightMe, count),
            size,
          );
          final waiting = _places(tester);
          board.show(_at(_toldMe('mason'), count));
          await tester.pumpWidget(board.build());
          await tester.pump(const Duration(seconds: 1));
          expect(button(tester).$1, NightCopy.whoIsWithYou);
          expect(_places(tester), waiting);
          await pressLikeAFinger(tester, find.byType(PrimaryButton));
          await tester.pump(const Duration(seconds: 1));
          expect(find.byType(HeldFace), findsOneWidget);
          expect(_places(tester), waiting);
          await pressAtLikeAFinger(tester, const Offset(10, 300));
          await tester.pump(const Duration(seconds: 1));
          expect(button(tester).$1, NightCopy.nothingToDo);
          expect(_places(tester), waiting);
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
    final before = _places(tester);
    final finger = await holdDown(tester, find.byType(OwnNightCard));
    await tester.pump(const Duration(seconds: 1));
    expect(_places(tester), before);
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

  testWidgets('a screen reader hears nothing of the sheep, and it takes no '
      'touch', (tester) async {
    final semantics = tester.ensureSemantics();
    await BoardHarness.of(Viewer.seer, dress: Dress.paper).pump(tester);
    final drawn = _drawn(tester);
    expect(drawn.debugSemantics, isNull);
    final hit = tester.hitTestOnBinding(_places(tester).first.center);
    expect(hit.path.map((entry) => entry.target), isNot(contains(drawn)));
    semantics.dispose();
  });

  testWidgets('a plain night has no paper to stand on, so no sheep', (
    tester,
  ) async {
    await BoardHarness.of(Viewer.seer).pump(tester);
    expect(find.byType(CountingSheep), findsNothing);
  });
}
