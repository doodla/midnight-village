import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/step_clock.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/village/friend_house.dart';

import '../../helpers/pump_skinned.dart';

/// How much of the lit glass, or of the sign, shows now.
double _shown(WidgetTester tester, String file) => tester
    .widget<ArtPicture>(
      find.byWidgetPredicate(
        (w) => w is ArtPicture && w.image.path.contains('/$file'),
      ),
    )
    .opacity!
    .value;

double _light(WidgetTester tester) => _shown(tester, 'light_');

Finder _sign(TokenId token) => find.byWidgetPredicate(
  (w) => w is ArtPicture && w.image.path.endsWith('sign_${token.name}.webp'),
);

/// What draws the light on the wall.
final _wall = find.descendant(
  of: find.byType(FriendHouse),
  matching: find.byType(CustomPaint),
);

/// Past the longest change: the light asks for no frame between two steps, so
/// `pumpAndSettle` would not wait for it.
Future<void> _rest(WidgetTester tester) async {
  await tester.pump(Motion.breath);
  await tester.pump();
}

Future<void> _pump(
  WidgetTester tester,
  HouseLight light, {
  TokenId? sign = TokenId.hare,
  bool still = false,
}) => pumpSkinned(
  tester,
  Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: FriendHouse(width: 65, light: light, sign: sign),
    ),
  ),
);

void main() {
  testWidgets('a house first built lit is lit at once and asks for no frame', (
    tester,
  ) async {
    await _pump(tester, HouseLight.lit);
    expect(_light(tester), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a friend sits down: the window warms, then rests lit', (
    tester,
  ) async {
    await _pump(tester, HouseLight.out, sign: null);
    expect(_light(tester), 0);
    await _pump(tester, HouseLight.lit);
    expect(_light(tester), 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(_light(tester), inExclusiveRange(0, 1));
    expect(_sign(TokenId.hare), findsOneWidget);
    await tester.pump(Motion.breath);
    await tester.pump();
    expect(_light(tester), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a friend leaves: the sign goes with the light', (tester) async {
    await _pump(tester, HouseLight.lit);
    await _pump(tester, HouseLight.out, sign: null);
    await tester.pump();
    await tester.pump(StepClock.step);
    expect(_light(tester), inExclusiveRange(0, 1));
    expect(_sign(TokenId.hare), findsOneWidget);
    await tester.pump(Motion.settle);
    await tester.pump();
    expect(_light(tester), 0);
    expect(_sign(TokenId.hare), findsNothing);
  });

  testWidgets('a dropped phone is an ember with its whole sign, neither lit '
      'nor out', (tester) async {
    await _pump(tester, HouseLight.lit);
    await _pump(tester, HouseLight.dimmed);
    await _rest(tester);
    expect(_light(tester), 0);
    expect(_shown(tester, 'ember.'), 1);
    expect(_shown(tester, 'sign_hare.'), 1);
  });

  testWidgets('a change in the middle of another goes on from where the light '
      'is', (tester) async {
    await _pump(tester, HouseLight.out);
    await _pump(tester, HouseLight.lit);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    final before = _light(tester);
    await _pump(tester, HouseLight.out);
    expect(_light(tester), closeTo(before, 0.001));
    await _rest(tester);
    expect(_light(tester), 0);
  });

  testWidgets('the wall round a window lights up as a friend sits down, and is '
      'dark again at rest', (tester) async {
    await _pump(tester, HouseLight.out, sign: null);
    expect(_wall, paintsNothing);
    await _pump(tester, HouseLight.lit);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    expect(
      _wall,
      paints
        ..path()
        ..path(),
    );
    await _rest(tester);
    expect(_wall, paintsNothing);
  });

  testWidgets('a friend who drops as they sit down: the wall light fades, it '
      'is not cut off', (tester) async {
    await _pump(tester, HouseLight.out, sign: null);
    await _pump(tester, HouseLight.lit);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    await _pump(tester, HouseLight.dimmed);
    expect(
      _wall,
      paints
        ..path()
        ..path(),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      _wall,
      paints
        ..path()
        ..path(),
    );
    await _rest(tester);
    expect(_wall, paintsNothing);
    expect(_light(tester), 0);
    expect(_shown(tester, 'ember.'), 1);
  });

  testWidgets('a friend back before their light is out keeps their sign', (
    tester,
  ) async {
    await _pump(tester, HouseLight.lit);
    await _pump(tester, HouseLight.out, sign: null);
    await tester.pump();
    await tester.pump(StepClock.step);
    await _pump(tester, HouseLight.lit);
    await _rest(tester);
    expect(_light(tester), 1);
    expect(_sign(TokenId.hare), findsOneWidget);
  });

  testWidgets('a sign changed or taken from a lit window changes at once', (
    tester,
  ) async {
    await _pump(tester, HouseLight.lit);
    await _pump(tester, HouseLight.lit, sign: TokenId.bell);
    expect(_sign(TokenId.bell), findsOneWidget);
    expect(_sign(TokenId.hare), findsNothing);
    await _pump(tester, HouseLight.lit, sign: null);
    expect(_sign(TokenId.bell), findsNothing);
    expect(_light(tester), 1);
  });

  testWidgets('every picture a house shows is in the list to decode ahead, at '
      'one size, whatever width it is drawn at; the practice signs are not', (
    tester,
  ) async {
    for (final token in TokenId.people) {
      for (var shape = 0; shape < FriendHouse.shapes; shape++) {
        await pumpSkinned(
          tester,
          FriendHouse(
            width: 65,
            light: HouseLight.lit,
            sign: token,
            shape: shape,
          ),
        );
        final context = tester.element(find.byType(FriendHouse));
        final listed = {
          for (final (image, size) in FriendHouse.pictures(context.skin))
            image.path: size,
        };
        final practice = TokenId.values.where((t) => t.practice);
        for (final sign in practice) {
          expect(listed, isNot(contains(context.skin.art.sign(sign).path)));
        }
        for (final picture in find.byType(ArtPicture).evaluate()) {
          final path = (picture.widget as ArtPicture).image.path;
          expect(listed[path], isNotNull, reason: path);
          final drawnFrom = (picture.widget as ArtPicture).decodeAt;
          expect(drawnFrom, listed[path], reason: 'one decode at any width');
        }
      }
    }
  });

  testWidgets('with reduced motion every change is there at once', (
    tester,
  ) async {
    await _pump(tester, HouseLight.out, sign: null, still: true);
    for (final light in [HouseLight.lit, HouseLight.dimmed, HouseLight.out]) {
      await _pump(
        tester,
        light,
        sign: light == HouseLight.out ? null : TokenId.hare,
        still: true,
      );
      expect(_light(tester), light.glass);
      expect(_shown(tester, 'ember.'), light.ember);
      expect(tester.hasRunningAnimations, isFalse);
    }
    expect(_sign(TokenId.hare), findsNothing);
  });

  testWidgets('it stands on its foot at the height it says, one repaint each', (
    tester,
  ) async {
    for (var shape = 0; shape < FriendHouse.shapes; shape++) {
      await pumpSkinned(
        tester,
        FriendHouse(width: 72, light: HouseLight.lit, shape: shape),
      );
      final box = tester.getRect(find.byType(FriendHouse));
      expect(box.width, 72);
      expect(box.height, closeTo(FriendHouse.heightFor(72, shape), 0.01));
      final front = tester.getRect(find.byType(ArtPicture).first);
      expect(front.bottom, closeTo(box.bottom, 0.01));
      expect(front.left, closeTo(box.left - FriendHouse.eaves(72), 0.01));
      expect(
        find.descendant(
          of: find.byType(FriendHouse),
          matching: find.byType(RepaintBoundary),
        ),
        findsOneWidget,
      );
    }
  });
}
