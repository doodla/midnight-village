import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/board_layout.dart';
import 'package:midnight_village/design_system/night/counting_sheep.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/night/sheep_on_band.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/paper_card.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../../helpers/component_sheet.dart';
import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/reach.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'board_harness.dart';
import 'sheep_harness.dart';

const _small = Size(360, 640);

/// Past the jump, and past the moment after it.
const _landed = Motion.sheepJump;
const _over = Duration(milliseconds: 1700);

Future<BoardHarness> _ten(
  WidgetTester tester, {
  Viewer viewer = Viewer.robber,
  double scale = 1,
}) {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  return pumpTable(tester, tableAt(viewer.nightMe, 10), _small);
}

Future<void> _tapSheep(WidgetTester tester) =>
    pressAtLikeAFinger(tester, sheepPlaces(tester)[sheepsEnd(tester)].center);

/// The top strip of the own paper that is the sheep's at rest: its corners and
/// its middle.
List<Offset> _strip(WidgetTester tester) {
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

void main() {
  testWidgets('a tap sends it over the gap and the next one back, and at rest '
      'it asks for no frame', (tester) async {
    await _ten(tester);
    final places = sheepPlaces(tester);
    expect(sheepsEnd(tester), 0);
    await tester.pump(const Duration(minutes: 5));
    expect(sheepsEnd(tester), 0, reason: 'it never goes by itself');
    for (final end in [1, 0, 1, 0]) {
      await _tapSheep(tester);
      await tester.pump(_landed);
      await tester.pump(_landed);
      expect(sheepsEnd(tester), end);
      expect(sheepPlaces(tester), places, reason: 'its ends never move');
      await tester.pump(_over);
      await tester.pump(_over);
      expect(sheepsEnd(tester), end, reason: 'one tap, one jump');
      expect(tester.binding.transientCallbackCount, 0);
    }
  });

  testWidgets('a tap while it is in the air does nothing and is not kept, '
      'where it left and where it lands', (tester) async {
    final board = await _ten(tester);
    final left = sheepsNear(tester).center;
    await _tapSheep(tester);
    final lands = sheepsNear(tester).center;
    for (final point in [left, ..._strip(tester), lands]) {
      final finger = await tester.startGesture(point);
      await tester.pump(fingerFrame);
      await finger.up();
      await tester.pump(fingerFrame);
    }
    await tester.pump(_over);
    await tester.pump(_over);
    expect(sheepsEnd(tester), 1);
    expect(lifted(tester), isEmpty);
    expect(board.sent, isEmpty);
  });

  for (final scale in const [1.0, 1.3, 1.6, 2.0]) {
    testWidgets('ten players on the smallest phone, text x$scale: every point '
        'of a card or a name is that card\'s, wherever the sheep stands, but '
        'for the moment after a jump', (tester) async {
      await _ten(tester, scale: scale);
      Map<Offset, String> cards() => {
        for (final point in pointsOver(Offset.zero & _small, step: 4))
          point: ?cardTapAt(point),
      };
      final before = cards();
      expect(before.values.toSet(), hasLength(greaterThanOrEqualTo(13)));
      for (final player in tenNames.skip(1)) {
        final name = tester.getRect(find.text(player.$1).first);
        for (final point in pointsOver(name, step: 4)) {
          expect(cardTapAt(point), contains(player.$1), reason: '$point');
        }
      }
      for (final end in [1, 0]) {
        final stood = sheepPlaces(tester)[sheepsEnd(tester)];
        expect(isSheepsTap(stood.center), isTrue, reason: 'its own body is');
        await _tapSheep(tester);
        await tester.pump(_landed);
        expect(sheepsEnd(tester), end);
        final touch = sheepsNear(tester);
        expect(fingerSized(touch.size), const Size.square(BoardLayout.minTap));
        for (final point in pointsOver(touch)) {
          expect(isSheepsTap(point), isTrue, reason: 'near, $point');
        }
        await tester.pump(_over);
        expect(cards(), before, reason: 'the cards have all of theirs again');
      }
    });
  }

  testWidgets('the sheep has its full room for one second after it lands, not '
      'a moment longer', (tester) async {
    await _ten(tester);
    bool full() => pointsOver(sheepsNear(tester)).every(isSheepsTap);
    await tester.pump();
    final places = sheepPlaces(tester);
    final finger = await tester.startGesture(places.first.center);
    await tester.pump(fingerFrame);
    await finger.up();
    await tester.pump();
    await tester.pump(Motion.sheepJump);
    expect(full(), isTrue);
    await tester.pump(Motion.sheepNear - const Duration(milliseconds: 2));
    expect(full(), isTrue);
    await tester.pump(const Duration(milliseconds: 4));
    expect(full(), isFalse);
  });

  testWidgets('the first tap on a card or a name beside it picks that card, '
      'and the sheep stays', (tester) async {
    await _ten(tester);
    final touch = sheepsNear(tester);
    final beside = <String, Offset>{};
    for (final point in pointsOver(touch)) {
      if (cardTapAt(point) case final name?) beside[name] = point;
    }
    expect(beside, isNotEmpty, reason: 'a full board has a name in its room');
    for (final MapEntry(key: name, value: point) in beside.entries) {
      await _ten(tester);
      await pressAtLikeAFinger(tester, point);
      await tester.pump(const Duration(seconds: 1));
      expect(lifted(tester).join(), contains(name));
      expect(sheepsEnd(tester), 0);
    }
  });

  for (final (table, count, size) in const [
    ('with air over it', 5, Size(411, 915)),
    ('under ten names', 10, _small),
  ]) {
    testWidgets('at rest $table it takes a finger 48 by 48, on both papers', (
      tester,
    ) async {
      for (final scale in const [1.0, 1.3, 1.6]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpTable(tester, tableAt(Viewer.robber.nightMe, count), size);
        for (var i = 0; i < 2; i++) {
          final detector = find.descendant(
            of: find.byType(CountingSheep),
            matching: find.byType(GestureDetector),
          );
          final area = fingerSized(
            hitArea(tester.renderObject<RenderBox>(detector)),
          );
          expect(area, const Size.square(BoardLayout.minTap));
          await _tapSheep(tester);
          await tester.pump(_landed);
          await tester.pump(_over);
        }
      }
    });
  }

  testWidgets('a second tap on it, where a name lies, picks nobody', (
    tester,
  ) async {
    final board = await _ten(tester);
    for (var i = 0; i < 4; i++) {
      final touch = sheepsNear(tester);
      final name = pointsOver(
        touch,
      ).firstWhere((p) => cardTapAt(p) != null, orElse: () => touch.center);
      if (i == 0) {
        await _tapSheep(tester);
      } else {
        await pressAtLikeAFinger(
          tester,
          Offset(name.dx, sheepsNear(tester).top + 2),
        );
      }
      expect(sheepsEnd(tester), i.isEven ? 1 : 0, reason: 'tap $i');
      await tester.pump(_landed);
    }
    await tester.pump(_over);
    expect(lifted(tester), isEmpty);
    expect(board.sent, isEmpty);
  });

  testWidgets('the night ending in mid-jump leaves nothing behind', (
    tester,
  ) async {
    for (final ms in const [0, 100, 300, 500, 700, 1500]) {
      await _ten(tester);
      await _tapSheep(tester);
      await tester.pump(Duration(milliseconds: ms));
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.binding.transientCallbackCount, 0, reason: 'after $ms ms');
    }
  });

  testWidgets('a new turn in mid-jump does not stop it, and it stays where it '
      'landed', (tester) async {
    final board = await _ten(tester, viewer: Viewer.windowOneSleeper);
    await _tapSheep(tester);
    await tester.pump(const Duration(milliseconds: 200));
    board.show(tableAt(recordedMe('me_choose_prompt_mason'), 10));
    await tester.pumpWidget(board.build());
    await tester.pump(_over);
    expect(button(tester).$1, NightCopy.whoIsWithYou);
    expect(sheepsEnd(tester), 1);
  });

  testWidgets('reduce motion: it stands on the other side at once, with the '
      'same second after', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _ten(tester);
    bool full() => pointsOver(sheepsNear(tester)).every(isSheepsTap);
    await _tapSheep(tester);
    expect(sheepsEnd(tester), 1);
    final once = await screenPixels(tester);
    expect(full(), isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(await screenPixels(tester), once, reason: 'nothing travels');
    await tester.pump(Motion.sheepNear);
    expect(full(), isFalse);
    await _tapSheep(tester);
    expect(sheepsEnd(tester), 0);
    await tester.pump(_over);
  });

  testWidgets('it jumps alike asleep and awake: same places, same touch, '
      'same words', (tester) async {
    final semantics = tester.ensureSemantics();
    final seen = <String>{};
    for (final viewer in Viewer.values) {
      final board = await _ten(tester, viewer: viewer);
      final out = <Object>[];
      for (var i = 0; i < 2; i++) {
        out.add(sheepsNear(tester));
        await _tapSheep(tester);
        await tester.pump(_landed);
        out.addAll([sheepsEnd(tester), sheepsNear(tester)]);
        final node = tester.getSemantics(find.bySemanticsLabel('Sheep'));
        out.addAll([node.label, node.value, node.hint]);
        await tester.pump(_over);
      }
      expect(board.sent, isEmpty);
      seen.add('$out');
    }
    expect(seen, hasLength(1));
    semantics.dispose();
  });

  testWidgets('a screen reader says "Sheep", a button, and its tap is one '
      'jump', (tester) async {
    final semantics = tester.ensureSemantics();
    await _ten(tester);
    final sheep = find.semantics.byLabel(SpokenCopy.sheep);
    expect(sheep, findsOne);
    tester.semantics.tap(sheep);
    await tester.pump();
    await tester.pump(_over);
    await tester.pump(_over);
    expect(sheepsEnd(tester), 1);
    semantics.dispose();
  });

  testWidgets('no sound, no vibration: a jump calls nothing on the phone', (
    tester,
  ) async {
    await _ten(tester);
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _tapSheep(tester);
    await tester.pump(_over);
    expect(calls, isEmpty);
  });

  for (final viewer in const [Viewer.robber, Viewer.windowOneSleeper]) {
    final whose = viewer == Viewer.robber ? 'a waker' : 'a sleeper';
    for (final scale in const [1.0, 1.6, 2.0]) {
      testWidgets('$whose, text x$scale, the strip of paper under the sheep: a '
          'tap is its jump and leaves the picks, a hold shows the card and it '
          'stays, at rest and just after a jump', (tester) async {
        final board = await _ten(tester, viewer: viewer, scale: scale);
        if (viewer == Viewer.robber) await tapCard(tester, tenNames[1].$1);
        await tester.pump(const Duration(seconds: 1));
        final picks = lifted(tester);
        expect(picks, hasLength(viewer == Viewer.robber ? 1 : 0));
        final strip = _strip(tester);
        for (final rests in const [true, false]) {
          for (final point in strip) {
            // At the first end, at rest or within the second.
            while (sheepsEnd(tester) != 0 || !rests) {
              await _tapSheep(tester);
              await tester.pump(_landed);
              if (sheepsEnd(tester) == 0) break;
            }
            if (rests) await tester.pump(_over);
            final finger = await tester.startGesture(point);
            await tester.pump(fingerFrame);
            expect(find.byType(HeldFace), findsNothing);
            await tester.pump(HoldToReveal.holdDelay);
            await tester.pump(HoldToReveal.flip);
            await tester.pump(HoldToReveal.slowTap);
            expect(find.byType(HeldFace), findsOneWidget, reason: '$point');
            await finger.up();
            await tester.pump(fingerFrame);
            expect(find.byType(HeldFace), findsNothing);
            expect(sheepsEnd(tester), 0, reason: 'a hold moves nothing');
            expect(lifted(tester), picks);

            await pressAtLikeAFinger(tester, point);
            expect(sheepsEnd(tester), 1, reason: 'a tap at $point');
            expect(find.byType(HeldFace), findsNothing);
            expect(lifted(tester), picks);
            await tester.pump(_landed);
          }
        }
        await tester.pump(_over);
        expect(board.sent, isEmpty);
      });
    }
  }

  testWidgets('a finger on the strip bends the sheep, never the paper, and a '
      'hold gives the bend back', (tester) async {
    await _ten(tester);
    double sheep() => tester
        .widget<PressLayer>(
          find.descendant(
            of: find.byType(CountingSheep),
            matching: find.byType(PressLayer),
          ),
        )
        .press
        .value;
    double paper() => tester
        .widget<PaperCard>(
          find.ancestor(
            of: find.byType(OwnNightCard),
            matching: find.byType(PaperCard),
          ),
        )
        .press!
        .value;
    final finger = await tester.startGesture(_strip(tester).first);
    for (var i = 0; i < 5; i++) {
      await tester.pump(fingerFrame);
    }
    expect(sheep(), greaterThan(0.5));
    expect(paper(), 0);
    await tester.pump(HoldToReveal.holdDelay);
    await tester.pump(fingerFrame);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(HeldFace), findsOneWidget);
    expect(sheep(), 0);
    expect(paper(), 0);
    await finger.up();
    await tester.pump(_over);
  });

  testWidgets('a busy phone that hears a hold on the strip only as it ends '
      'shows the card, and the sheep still takes the next tap', (tester) async {
    await _ten(tester);
    final point = _strip(tester).first;
    final finger = await tester.createGesture();
    await finger.down(point, timeStamp: const Duration(seconds: 1));
    await tester.pump();
    await finger.up(timeStamp: const Duration(milliseconds: 1500));
    await tester.pump();
    expect(find.byType(HeldFace), findsOneWidget);
    await tester.pump(_over);
    await tester.pump(_over);
    expect(find.byType(HeldFace), findsNothing);
    expect(sheepsEnd(tester), 0);
    await pressAtLikeAFinger(tester, point);
    expect(sheepsEnd(tester), 1);
    await tester.pump(_over);
  });

  testWidgets('the own card, from its top edge down, is none of the sheep\'s', (
    tester,
  ) async {
    for (final scale in const [1.0, 1.6, 2.0]) {
      await _ten(tester, scale: scale);
      final card = tester.getRect(find.byType(OwnNightCard));
      final low = _strip(tester).last.dy;
      expect(card.top - low, greaterThan(12), reason: 'air between');
      for (var i = 0; i < 2; i++) {
        expect(pointsOver(card).where(isSheepsTap), isEmpty);
        await _tapSheep(tester);
        await tester.pump(_landed);
        await _tapSheep(tester);
        await tester.pump(_landed);
      }
      await tester.pump(_over);
    }
  });

  testWidgets('its own card open just after a jump, no touch is the sheep\'s', (
    tester,
  ) async {
    await _ten(tester);
    await _tapSheep(tester);
    await tester.pump(_landed);
    final touch = sheepsNear(tester);
    final finger = await holdDown(tester, find.byType(OwnNightCard));
    await tester.pump(const Duration(milliseconds: 100));
    expect(pointsOver(touch).where(isSheepsTap), isEmpty);
    await finger.up();
    await tester.pump(_over);
    await tester.pump(_over);
    expect(sheepsEnd(tester), 1);
    await _tapSheep(tester);
    expect(sheepsEnd(tester), 0, reason: 'the card is down again');
    await tester.pump(_over);
  });

  testWidgets('one that only listens in, round the whole board, does not take '
      'the sheep\'s tap', (tester) async {
    await _ten(tester);
    final placed = tester.widget<SheepOnBand>(find.byType(SheepOnBand));
    var heard = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: skinTheme(skinsUnderTest.values.first),
        home: GroundScope(
          ground: GroundKind.night,
          child: DressScope(
            dress: Dress.paper,
            child: SheepOnBand(
              layout: placed.layout,
              under: placed.under,
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (_) => heard++,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
    await _tapSheep(tester);
    expect(heard, 1);
    expect(sheepsEnd(tester), 1);
    await tester.pump(_over);
  });

  testWidgets('a jump draws the sheep again and nothing else', (tester) async {
    await _ten(tester);
    await _tapSheep(tester);
    await tester.pump(fingerFrame);
    final own = <RenderObject>{};
    void add(RenderObject o) {
      own.add(o);
      o.visitChildren(add);
    }

    add(tester.renderObject(find.byType(CountingSheep)));
    final painted = <RenderObject>[];
    debugOnProfilePaint = painted.add;
    try {
      for (var i = 0; i < 30; i++) {
        await tester.pump(fingerFrame);
      }
    } finally {
      debugOnProfilePaint = null;
    }
    expect(painted, isNotEmpty);
    expect(
      painted.where((o) => !own.contains(o)).map((o) => o.toStringShort()),
      isEmpty,
    );
    await tester.pump(_over);
  });
}
