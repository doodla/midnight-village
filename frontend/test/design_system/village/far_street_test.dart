import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/village/friend_house.dart';

import '../../helpers/pump_skinned.dart';

Finder _pictures(String name) => find.byWidgetPredicate(
  (w) => w is ArtPicture && w.image.path.contains('/village/$name'),
);

/// How much of each friend's light shows, in seat order.
List<double> _lights(WidgetTester tester) => [
  for (final light in tester.widgetList<ArtPicture>(_pictures('light_')))
    light.opacity!.value,
];

/// How much of each friend's house shows, in seat order.
List<double> _houses(WidgetTester tester) => [
  for (final house in tester.widgetList<ArtPicture>(_pictures('house_')))
    house.opacity?.value ?? 1,
];

Future<void> _pump(
  WidgetTester tester,
  Animation<double> clock,
  SkyTurn turn, {
  int friends = 5,
  List<HouseLight>? homes,
  Size size = const Size(360, 640),
  bool homesGo = false,
  Key? key,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpSkinned(
    tester,
    SizedBox.fromSize(
      size: size,
      child: SkyStage(
        key: key,
        clock: clock,
        turn: turn,
        homes: homes ?? List.filled(friends, HouseLight.lit),
        homesGo: homesGo,
      ),
    ),
  );
}

void main() {
  for (final (turn, first, last) in [
    (SkyTurn.nightfall, 1.0, 0.0),
    (SkyTurn.dawn, 0.0, 1.0),
    (SkyTurn.evening, 0.0, 1.0),
  ]) {
    testWidgets('at the ${turn.name} the windows change one after another, in '
        'seat order, before the arriving screen stands over them', (
      tester,
    ) async {
      final clock = AnimationController(vsync: tester);
      addTearDown(clock.dispose);
      await _pump(tester, clock, turn);
      expect(_lights(tester), List.filled(5, first));
      final changed = <int>[];
      final stands = switch (turn) {
        SkyTurn.dawn =>
          Motion.dawnStand.inMilliseconds / Motion.dawn.inMilliseconds,
        SkyTurn.evening =>
          Motion.homeStand.inMilliseconds / Motion.playAgain.inMilliseconds,
        _ => Motion.nightStand.inMilliseconds / Motion.nightfall.inMilliseconds,
      };
      for (var t = 0.0; t < stands; t += 0.005) {
        clock.value = t;
        for (final (seat, shown) in _lights(tester).indexed) {
          if (shown == last && !changed.contains(seat)) changed.add(seat);
        }
      }
      expect(changed, [0, 1, 2, 3, 4]);
    });
  }

  testWidgets('in the evening all ten windows are lit before the houses go, '
      'and they go wholly: never two villages', (tester) async {
    final clock = AnimationController(vsync: tester);
    addTearDown(clock.dispose);
    await _pump(tester, clock, SkyTurn.evening, friends: 10);
    clock.value =
        Motion.homeStand.inMilliseconds / Motion.playAgain.inMilliseconds;
    expect(_lights(tester), List.filled(10, 1.0));
    clock.value = Motion.fold.inMilliseconds / Motion.playAgain.inMilliseconds;
    expect(_lights(tester), everyElement(lessThan(1)), reason: 'board falls');
    clock.value = Motion.homesGo.begin;
    expect(_lights(tester), List.filled(10, 1.0));
    expect(_houses(tester), List.filled(10, 1.0));
    clock.value = Motion.homesGo.end;
    expect(_lights(tester), List.filled(10, 0.0));
    expect(_houses(tester), List.filled(10, 0.0));
    expect(_pictures('hill'), findsOneWidget);
  });

  testWidgets('the houses are drawn whole through every change but the one '
      'they go out in', (tester) async {
    for (final turn in [SkyTurn.nightfall, SkyTurn.dawn]) {
      await _pump(tester, kAlwaysCompleteAnimation, turn, key: UniqueKey());
      for (final house in tester.widgetList<ArtPicture>(_pictures('house_'))) {
        expect(house.opacity, isNull);
      }
    }
  });

  testWidgets('the houses go out together, whoever is home, once every window '
      'is dark', (tester) async {
    final clock = AnimationController(vsync: tester);
    addTearDown(clock.dispose);
    await _pump(
      tester,
      clock,
      SkyTurn.nightfall,
      homes: [
        HouseLight.lit,
        HouseLight.dimmed,
        HouseLight.out,
        for (var seat = 3; seat < 10; seat++) HouseLight.dimmed,
      ],
      homesGo: true,
    );
    const goes = Motion.housesGo;
    for (final (t, shown) in [
      (0.0, 1.0),
      (goes.begin, 1.0),
      ((goes.begin + goes.end) / 2, 0.5),
      (goes.end, 0.0),
      (1.0, 0.0),
    ]) {
      clock.value = t;
      expect(_houses(tester), hasLength(10));
      for (final house in _houses(tester)) {
        expect(house, closeTo(shown, 1e-6), reason: 'at $t');
      }
      if (t < goes.begin) continue;
      for (final name in ['light_', 'ember']) {
        for (final light in tester.widgetList<ArtPicture>(_pictures(name))) {
          expect(light.opacity!.value, 0, reason: 'at $t');
        }
      }
    }
  });

  testWidgets('a change that becomes another midway: houses that have begun to '
      'go out go on out, others stay', (tester) async {
    const goes = Motion.housesGo;
    final middle = (goes.begin + goes.end) / 2;
    for (final (becomes, middleShown, endShown) in [
      (goes.begin / 2, 1.0, 1.0),
      (middle, 0.5, 0.0),
      (goes.end, 0.0, 0.0),
    ]) {
      final clock = AnimationController(vsync: tester)..value = becomes;
      addTearDown(clock.dispose);
      final key = UniqueKey();
      await _pump(tester, clock, SkyTurn.nightfall, homesGo: true, key: key);
      await _pump(tester, clock, SkyTurn.nightfall, key: key);
      for (final (t, shown) in [(middle, middleShown), (1.0, endShown)]) {
        if (t < becomes) continue;
        clock.value = t;
        for (final house in _houses(tester)) {
          expect(house, closeTo(shown, 1e-6), reason: 'from $becomes at $t');
        }
      }
    }
  });

  testWidgets('one house a friend, side by side, on the hill and on the stage, '
      'for every size of table', (tester) async {
    for (final size in const [Size(360, 640), Size(411, 915), Size(800, 600)]) {
      for (var friends = 3; friends <= 10; friends++) {
        await _pump(
          tester,
          kAlwaysDismissedAnimation,
          SkyTurn.nightfall,
          friends: friends,
          size: size,
          key: UniqueKey(),
        );
        final houses = [
          for (final house in _pictures('house_').evaluate())
            tester.getRect(find.byWidget(house.widget)),
        ];
        expect(houses, hasLength(friends));
        final hill = tester.getRect(_pictures('hill'));
        for (final (seat, house) in houses.indexed) {
          expect(house.left, greaterThanOrEqualTo(hill.left));
          expect(house.right, lessThanOrEqualTo(hill.right));
          expect(house.bottom, greaterThan(hill.top));
          expect(house.bottom, lessThan(hill.bottom));
          if (seat > 0) {
            final before = houses[seat - 1];
            expect(house.center.dx, greaterThan(before.right));
          }
        }
      }
    }
  });

  testWidgets('ten windows take no longer than three', (tester) async {
    for (final turn in [SkyTurn.nightfall, SkyTurn.dawn]) {
      final (stretch, whole) = turn == SkyTurn.dawn
          ? (Motion.windowsLight, Motion.dawn)
          : (Motion.windowsDark, Motion.nightfall);
      final end =
          stretch.end +
          Motion.windowTurns.inMilliseconds / whole.inMilliseconds;
      for (final friends in [3, 10]) {
        await _pump(
          tester,
          AlwaysStoppedAnimation(end),
          turn,
          friends: friends,
          key: UniqueKey(),
        );
        final last = turn == SkyTurn.dawn ? 1.0 : 0.0;
        expect(_lights(tester), List.filled(friends, last));
      }
    }
  });

  testWidgets('a dropped phone is an ember, who left a dark window, each at '
      'its own seat', (tester) async {
    await _pump(
      tester,
      kAlwaysCompleteAnimation,
      SkyTurn.dawn,
      homes: const [HouseLight.lit, HouseLight.dimmed, HouseLight.out],
    );
    final houses = _pictures('house_');
    expect(houses, findsNWidgets(3));
    expect(_pictures('light_'), findsOneWidget);
    expect(
      tester.getCenter(_pictures('light_')).dx,
      closeTo(tester.getCenter(houses.at(0)).dx, 2),
    );
    expect(
      tester.getCenter(_pictures('ember')).dx,
      closeTo(tester.getCenter(houses.at(1)).dx, 2),
    );
  });

  testWidgets('news that lands while the street is on screen moves no window '
      'and no house; the next change has it', (tester) async {
    final clock = AnimationController(vsync: tester)..value = 0.5;
    addTearDown(clock.dispose);
    await _pump(tester, clock, SkyTurn.dawn, friends: 3);
    const later = [HouseLight.lit, HouseLight.out, HouseLight.lit];
    await _pump(tester, clock, SkyTurn.dawn, homes: [...later, later.first]);
    expect(_pictures('house_'), findsNWidgets(3));
    expect(_pictures('light_'), findsNWidgets(3));
    final next = AnimationController(vsync: tester)..value = 0.5;
    addTearDown(next.dispose);
    await _pump(tester, next, SkyTurn.dawn, homes: later);
    expect(_pictures('light_'), findsNWidgets(2));
  });

  testWidgets('a light that is not changing repaints nothing', (tester) async {
    final clock = AnimationController(vsync: tester);
    addTearDown(clock.dispose);
    await _pump(tester, clock, SkyTurn.nightfall);
    var told = 0;
    for (final light in tester.widgetList<ArtPicture>(_pictures('light_'))) {
      light.opacity!.addListener(() => told++);
    }
    for (final t in [0.01, 0.05, 0.1, 0.65, 0.8, 1.0]) {
      clock.value = t;
    }
    // Each window's one change from lit to dark, seen once between the two.
    expect(told, 5);
  });

  testWidgets('no table known: a hill with no houses', (tester) async {
    await _pump(tester, kAlwaysDismissedAnimation, SkyTurn.dawn, friends: 0);
    expect(_pictures('house_'), findsNothing);
    expect(_pictures('hill'), findsOneWidget);
  });

  testWidgets('the hill stands under its line, and covers the stage below it', (
    tester,
  ) async {
    await _pump(
      tester,
      kAlwaysDismissedAnimation,
      SkyTurn.nightfall,
      size: SkyStage.design,
    );
    final hill = tester.getRect(_pictures('hill'));
    final roofs = tester.getRect(_pictures('roofs'));
    expect(hill.left, 0);
    expect(hill.right, SkyStage.design.width);
    expect(hill.top, lessThanOrEqualTo(SkyStage.hillTop));
    expect(roofs.top, lessThan(hill.bottom));
    expect(roofs.bottom, SkyStage.design.height);
  });

  test('no two neighbours have the same front', () {
    for (var seat = 1; seat < 10; seat++) {
      expect(FriendHouse.shapeOf(seat), isNot(FriendHouse.shapeOf(seat - 1)));
    }
  });
}
