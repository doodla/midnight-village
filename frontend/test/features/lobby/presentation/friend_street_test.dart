import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/village/friend_house.dart';
import 'package:midnight_village/features/lobby/presentation/friend_street.dart';

import '../../../helpers/pump_skinned.dart';

// 02's street: a house for each friend, a dark one for each seat waited for.

StreetPlan _plan(int houses, {double widestWord = 40, double room = 363}) =>
    StreetPlan.of(
      houses: houses,
      room: room,
      widestWord: widestWord,
      nameSize: 16,
      padding: 20,
    );

const _names = [
  'Ana', 'Ben', 'Cleo', 'Dev', 'Esme', //
  'Fin', 'Gus', 'Hana', 'Ida', 'Jo',
];

StreetFriend _friend(int i, {bool away = false}) => StreetFriend(
  id: i,
  name: _names[i],
  token: TokenId.values[i],
  own: i == 0,
  away: away,
);

Future<void> _pump(
  WidgetTester tester,
  List<StreetFriend> friends, {
  int? seats,
  bool still = false,
}) => pumpSkinned(
  tester,
  Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: SizedBox(
        width: 340,
        child: FriendStreet(friends: friends, fewest: 3, seats: seats),
      ),
    ),
  ),
);

List<HouseLight> _lights(WidgetTester tester) => [
  for (final house in tester.widgetList<FriendHouse>(find.byType(FriendHouse)))
    house.light,
];

void main() {
  group('the plan', () {
    test('up to five stand in one row, then two even rows', () {
      expect(
        [for (var n = 3; n <= 10; n++) _plan(n).across],
        [
          3, 4, 5, 3, 4, 4, 5, 5, //
        ],
      );
    });

    test('no house is left alone at the end of a street', () {
      for (var n = 3; n <= 10; n++) {
        for (final word in [30.0, 80.0, 140.0]) {
          final rows = _plan(n, widestWord: word).rowsOf(n);
          final lengths = [for (final (from, to) in rows) to - from];
          expect(lengths.reduce((a, b) => a + b), n);
          expect(
            lengths.reduce((a, b) => a > b ? a : b) -
                lengths.reduce((a, b) => a < b ? a : b),
            lessThanOrEqualTo(1),
            reason: '$n houses, a word of $word: $lengths',
          );
        }
      }
    });

    test('names never go under the reading floor before the row is shorter, '
        'and the widest word always fits its place', () {
      for (var n = 3; n <= 10; n++) {
        for (var word = 30.0; word <= 150; word += 10) {
          final plan = _plan(n, widestWord: word);
          expect(plan.nameSize, greaterThanOrEqualTo(16 * 0.86));
          expect(
            word * plan.nameSize / 16 + 20,
            lessThanOrEqualTo(plan.place + 0.5),
          );
          expect(plan.house, lessThanOrEqualTo(plan.place));
        }
      }
    });
  });

  testWidgets('a friend here has a lit window and their name; a seat waited '
      'for is dark, up to the fewest a game takes', (tester) async {
    await _pump(tester, [_friend(0)]);
    expect(_lights(tester), [
      HouseLight.lit, HouseLight.out, HouseLight.out, //
    ]);
    expect(find.text('Ana'), findsOneWidget);
  });

  testWidgets('a table set for eight shows eight houses and says "5 of 8"', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, [for (var i = 0; i < 5; i++) _friend(i)], seats: 8);
    expect(_lights(tester).where((l) => l == HouseLight.out), hasLength(3));
    expect(
      find.bySemanticsLabel(TableCopy.seated.fill({'d': 5, 'n': 8})),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('a dropped phone burns low where it was, its name still there', (
    tester,
  ) async {
    await _pump(tester, [_friend(0), _friend(1, away: true), _friend(2)]);
    expect(_lights(tester), [
      HouseLight.lit, HouseLight.dimmed, HouseLight.lit, //
    ]);
    expect(find.text('Ben'), findsOneWidget);
  });

  testWidgets('a friend who sits down: their house is dark for one frame, then '
      'its light comes on', (tester) async {
    final three = [for (var i = 0; i < 3; i++) _friend(i)];
    await _pump(tester, three);
    await _pump(tester, [...three, _friend(3)]);
    expect(_lights(tester).last, HouseLight.out);
    await tester.pump();
    expect(_lights(tester), everyElement(HouseLight.lit));
    await tester.pumpAndSettle();
  });

  testWidgets('a friend who leaves: the light goes out where it was, then the '
      'house goes', (tester) async {
    final four = [for (var i = 0; i < 4; i++) _friend(i)];
    await _pump(tester, four);
    await _pump(tester, [four[0], four[2], four[3]]);
    expect(_lights(tester)[1], HouseLight.out);
    await tester.pump(Motion.settle);
    await tester.pump();
    expect(find.byType(FriendHouse), findsNWidgets(3));
    expect(_lights(tester), everyElement(HouseLight.lit));
    await tester.pumpAndSettle();
  });

  testWidgets('with reduced motion both are simply so', (tester) async {
    final four = [for (var i = 0; i < 4; i++) _friend(i)];
    await _pump(tester, four, still: true);
    await _pump(tester, four.sublist(0, 3), still: true);
    expect(find.byType(FriendHouse), findsNWidgets(3));
    await _pump(tester, four, still: true);
    expect(_lights(tester), everyElement(HouseLight.lit));
  });
}
