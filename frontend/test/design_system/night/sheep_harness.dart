import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/counting_sheep.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/night/sheep_on_band.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

import '../../helpers/settled_parts.dart' show takesTapOrHold;
import '../../helpers/sheet/sheet_data.dart';
import 'board_harness.dart';

/// Where the sheep is drawn standing at each of its two ends, down to the
/// papers' top edge (its feet are in their tears).
List<Rect> sheepPlaces(WidgetTester tester) {
  final sheep = tester.widget<CountingSheep>(find.byType(CountingSheep));
  final origin = tester.getTopLeft(find.byType(CountingSheep));
  final width = CountingSheep.widthFor(sheep.height);
  return [
    for (final feet in [sheep.ends.$1, sheep.ends.$2])
      Rect.fromLTRB(
        origin.dx + feet.dx - width / 2,
        origin.dy + feet.dy - sheep.height,
        origin.dx + feet.dx + width / 2,
        origin.dy + SheepOnBand.over,
      ),
  ];
}

/// [me]'s phone at one table of [count], the same people in the same seats
/// whoever looks: only what the phone is asked differs.
Map<String, dynamic> tableAt(Map<String, dynamic> me, int count) {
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

Future<BoardHarness> pumpTable(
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

/// Whose a tap at [point] is: the sheep, a card, or another (null: nobody
/// takes it).
Widget? tapOwnerAt(Offset point) {
  final result = HitTestResult();
  RendererBinding.instance.hitTestInView(result, point, 0);
  return tapOwnerIn(result);
}

Widget? tapOwnerIn(HitTestResult result) {
  for (final entry in result.path) {
    final target = entry.target;
    if (target is! RenderObject) continue;
    final creator = target.debugCreator;
    if (creator is! DebugCreator) continue;
    var taps = false;
    Widget? owner;
    bool look(Element e) {
      if (takesTapOrHold(e.widget)) taps = true;
      if (e.widget is FaceDownCard || e.widget is CountingSheep) {
        owner = e.widget;
      }
      return owner == null;
    }

    if (look(creator.element)) creator.element.visitAncestorElements(look);
    if (taps) return owner ?? creator.element.widget;
  }
  return null;
}

bool isSheepsTap(Offset point) => tapOwnerAt(point) is CountingSheep;

/// The card [owner] is, by its owner's name (null: it is none).
String? cardOf(Widget? owner) => switch (owner) {
  FaceDownCard(:final ownerName, :final semanticLabel) =>
    ownerName ?? semanticLabel ?? '?',
  _ => null,
};

/// The card a tap at [point] is for, by its owner's name (null: none).
String? cardTapAt(Offset point) => cardOf(tapOwnerAt(point));

/// The room that is the sheep's alone just after a jump: a finger's, round
/// its middle where it stands.
Rect sheepsNear(WidgetTester tester) {
  final sheep = tester.widget<CountingSheep>(find.byType(CountingSheep));
  final feet = sheepsEnd(tester) == 0 ? sheep.ends.$1 : sheep.ends.$2;
  return CountingSheep.nearAt(
    feet,
    sheep.height,
  ).shift(tester.getTopLeft(find.byType(CountingSheep)));
}

/// The top strip of the own paper that is the sheep's at rest: its corners and
/// its middle.
List<Offset> sheepsStrip(WidgetTester tester) {
  final sheep = tester.widget<CountingSheep>(find.byType(CountingSheep));
  final box = CountingSheep.touchAt(
    sheep.ends.$1,
    sheep.height,
  ).shift(tester.getTopLeft(find.byType(CountingSheep)));
  final edge = sheepPlaces(tester).first.bottom;
  return [
    Offset(box.center.dx, (edge + box.bottom) / 2),
    for (final x in [box.left + 1, box.right - 1])
      for (final y in [edge + 1, box.bottom - 1]) Offset(x, y),
  ];
}

/// Which end it stands at, 0 or 1, by where it takes a tap.
int sheepsEnd(WidgetTester tester) {
  final x = tester
      .getCenter(
        find.descendant(
          of: find.byType(CountingSheep),
          matching: find.byType(GestureDetector),
        ),
      )
      .dx;
  final places = sheepPlaces(tester);
  return (places[0].center.dx - x).abs() < (places[1].center.dx - x).abs()
      ? 0
      : 1;
}

Iterable<Offset> pointsOver(Rect area, {double step = 2}) sync* {
  for (var x = area.left + step / 2; x < area.right; x += step) {
    for (var y = area.top + step / 2; y < area.bottom; y += step) {
      yield Offset(x, y);
    }
  }
}
