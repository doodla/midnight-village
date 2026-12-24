import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/you_tag.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/primitives/twine.dart';
import 'package:midnight_village/design_system/village/friend_house.dart';
import 'package:midnight_village/features/lobby/presentation/friend_street.dart';
import 'package:midnight_village/features/lobby/presentation/street_plan.dart';

import '../../../helpers/pump_skinned.dart';

// 02's street: a house for each friend, a dark one for each seat waited for.

StreetPlan _plan(int houses, {double widestWord = 40, double room = 363}) =>
    StreetPlan.of(
      houses: houses,
      room: room,
      widestWord: widestWord,
      nameSize: 16,
      padding: 20,
      leastName: 14,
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

/// Past a whole arrival: the light asks for no frame between two steps, so
/// `pumpAndSettle` would not wait for it.
Future<void> _rest(WidgetTester tester) async {
  await tester.pump(Motion.breath);
  await tester.pumpAndSettle();
}

/// How much of each window's lit glass shows now.
List<double> _glass(WidgetTester tester) => [
  for (final glass in tester.widgetList<ArtPicture>(
    find.byWidgetPredicate(
      (w) => w is ArtPicture && w.image.path.contains('/light_'),
    ),
  ))
    glass.opacity!.value,
];

/// How much of [name]'s slip shows now.
double _name(WidgetTester tester, String name) => tester
    .widget<FadeTransition>(
      find
          .ancestor(of: find.text(name), matching: find.byType(FadeTransition))
          .first,
    )
    .opacity
    .value;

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
        for (var word = 30.0; word <= 320; word += 10) {
          final plan = _plan(n, widestWord: word);
          expect(plan.nameSize, greaterThanOrEqualTo(14 * 0.99));
          expect(
            word * plan.nameSize / 16 + 20,
            lessThanOrEqualTo(plan.slip + 0.5),
          );
          expect(plan.house, lessThanOrEqualTo(plan.place));
        }
      }
    });
  });

  testWidgets('a friend who sits down builds their own house and no other, and '
      'their light draws nothing else again', (tester) async {
    var drawn = 0;
    Widget street(List<StreetFriend> friends) => Column(
      children: [
        CustomPaint(size: const Size(300, 9), painter: _Counts(() => drawn++)),
        SizedBox(
          width: 312,
          child: FriendStreet(fewest: 3, seats: 5, friends: friends),
        ),
      ],
    );
    await pumpSkinned(tester, street([_friend(1), _friend(2)]));
    await tester.pumpAndSettle();
    final built = <int>[];
    debugOnRebuildDirtyWidget = (e, _) {
      if (e.widget case FriendHouse(:final sign?)) built.add(sign.index);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await pumpSkinned(tester, street([_friend(1), _friend(2), _friend(3)]));
    expect(built, [3]);
    built.clear();
    drawn = 0;
    await tester.pumpAndSettle();
    expect(built, isEmpty);
    expect(drawn, 0, reason: 'the rest of the page is not drawn again');
    debugOnRebuildDirtyWidget = null;
  });

  testWidgets('long names, ten on a narrow phone and rows of four and three: '
      'at least three houses to a row, no two slips touch and none leaves the '
      'screen', (tester) async {
    const long = [
      'Christopher', 'Maximiliano', 'Rosalind Fairweather', 'Esmeralda', //
      'Bartholomew', 'Ida', 'Wolfgang Amadeus', 'Penelope', 'Jo', 'Theodora',
    ];
    const seven = [
      'Christopher', 'Ben', 'Cleo', 'Dev', //
      'Alexander Hamilton', 'Fin', 'Rosalind Fairweather',
    ];
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (names, width, own) in [
      for (var own = 0; own < 10; own++) (long, 360.0, own),
      for (final width in [360.0, 390.0, 430.0])
        for (var own = 0; own < 7; own++) (seven, width, own),
    ]) {
      tester.view.physicalSize = Size(width, 900);
      await pumpSkinned(
        tester,
        SizedBox(
          width: width - 48,
          child: FriendStreet(
            fewest: 3,
            friends: [
              for (final (i, name) in names.indexed)
                StreetFriend(
                  id: i,
                  name: name,
                  token: TokenId.values[i],
                  own: i == own,
                ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final rows = <double, int>{};
      for (final e in find.byType(FriendHouse).evaluate()) {
        final foot = tester.getRect(find.byWidget(e.widget)).bottom;
        rows[foot] = (rows[foot] ?? 0) + 1;
      }
      expect(rows.values, everyElement(greaterThanOrEqualTo(3)));
      // A lower name hangs from its own door.
      if (names == long) {
        expect(find.byType(Twine), findsAtLeastNWidgets(rows.length));
      }
      final slips = [
        for (final e in [
          ...find.byType(PaperPiece).evaluate(),
          ...find.byType(YouTag).evaluate(),
        ])
          tester.getRect(find.byWidget(e.widget)),
      ];
      expect(slips.length, greaterThanOrEqualTo(names.length + 1));
      for (final (i, slip) in slips.indexed) {
        expect(slip.left, greaterThanOrEqualTo(0));
        expect(slip.right, lessThanOrEqualTo(width));
        for (final other in slips.skip(i + 1)) {
          final both = slip.intersect(other);
          final inside =
              slip.contains(other.center) || other.contains(slip.center);
          expect(
            inside || both.width <= 0.5 || both.height <= 0.5,
            isTrue,
            reason: 'own $own: $slip on $other',
          );
        }
      }
    }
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

  testWidgets('a friend who sits down: their house and name are dark at first, '
      'then come on; at once with reduced motion', (tester) async {
    final three = [for (var i = 0; i < 3; i++) _friend(i)];
    await _pump(tester, three);
    await _pump(tester, [...three, _friend(3)]);
    expect(_glass(tester), [1, 1, 1, 0]);
    expect(_name(tester, 'Dev'), 0);
    expect(_name(tester, 'Cleo'), 1);
    await _rest(tester);
    expect(_glass(tester), [1, 1, 1, 1]);
    expect(_name(tester, 'Dev'), 1);

    await _pump(tester, [...three, _friend(3), _friend(4)], still: true);
    expect(_glass(tester), everyElement(1));
    expect(_name(tester, 'Esme'), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a house that moves to the second row stays lit: only the new '
      'friend arrives', (tester) async {
    final four = [for (var i = 0; i < 4; i++) _friend(i)];
    await _pump(tester, four);
    await _pump(tester, [...four, _friend(4)]);
    await _rest(tester);
    await _pump(tester, [...four, _friend(4), _friend(5)]);
    expect(_glass(tester), [1, 1, 1, 1, 1, 0]);
    expect(_name(tester, 'Esme'), 1);
    await _rest(tester);
    expect(_glass(tester), everyElement(1));
  });

  testWidgets('their phone is heard a moment after the join: the light comes '
      'on whole at once, and burns low only if it is never heard', (
    tester,
  ) async {
    final three = [for (var i = 0; i < 3; i++) _friend(i)];
    await _pump(tester, three);
    await _pump(tester, [...three, _friend(3, away: true)]);
    await tester.pump();
    expect(_lights(tester).last, HouseLight.lit);
    // Heard, then dropped: that is a drop.
    await _pump(tester, [...three, _friend(3)]);
    expect(_lights(tester).last, HouseLight.lit);
    await _pump(tester, [...three, _friend(3, away: true)]);
    expect(_lights(tester).last, HouseLight.dimmed);

    await _pump(tester, [...three, _friend(3), _friend(4, away: true)]);
    await tester.pump();
    expect(_lights(tester).last, HouseLight.lit);
    await tester.pump(const Duration(seconds: 6));
    expect(_lights(tester).last, HouseLight.dimmed);
    await _rest(tester);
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
    await _rest(tester);
  });

  testWidgets('comes, goes and comes again: each time its whole while', (
    tester,
  ) async {
    final three = [for (var i = 0; i < 3; i++) _friend(i)];
    final unheard = [...three, _friend(3, away: true)];
    await _pump(tester, three);
    await _pump(tester, unheard);
    await tester.pump(const Duration(seconds: 2));
    await _pump(tester, three);
    await tester.pump(const Duration(seconds: 2));
    await _pump(tester, unheard);
    await tester.pump(const Duration(seconds: 4));
    expect(_lights(tester).last, HouseLight.lit);
    await tester.pump(const Duration(seconds: 2));
    expect(_lights(tester).last, HouseLight.dimmed);

    // The light of the second going out is not cut short by the first.
    await _pump(tester, three);
    await tester.pump(Motion.settle ~/ 3);
    await _pump(tester, unheard);
    await tester.pump(Motion.settle ~/ 3);
    await _pump(tester, three);
    await tester.pump(Motion.settle ~/ 2);
    await tester.pump();
    expect(find.byType(FriendHouse), findsNWidgets(4));
    await tester.pump(Motion.settle);
    await tester.pump();
    expect(find.byType(FriendHouse), findsNWidgets(3));
  });

  testWidgets('sits down heard, then drops at once: that is a drop', (
    tester,
  ) async {
    final three = [for (var i = 0; i < 3; i++) _friend(i)];
    await _pump(tester, three);
    await _pump(tester, [...three, _friend(3)]);
    await tester.pump(const Duration(seconds: 1));
    await _pump(tester, [...three, _friend(3, away: true)]);
    expect(_lights(tester).last, HouseLight.dimmed);
    await _rest(tester);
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

class _Counts extends CustomPainter {
  _Counts(this.onPaint);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(_Counts old) => false;
}
