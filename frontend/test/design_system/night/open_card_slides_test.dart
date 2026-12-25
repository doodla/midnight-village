// The night's card that opened by itself (told) or at a tap (peeked), at twice
// the text: whole at 360x640; on a shorter phone every line of it is reached
// by a finger that slides it, which leaves it there. A touch that slides
// nothing puts it away, as where there is nothing to slide.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../helpers/finger.dart';
import '../../helpers/sheet/story_samples.dart';
import 'board_harness.dart';

final _nights = {...allNights, ...worstNights};

final _card = find.byType(HeldFace);

ScrollPosition? _slide(WidgetTester tester) {
  final all = tester.stateList<ScrollableState>(
    find.descendant(of: _card, matching: find.byType(Scrollable)),
  );
  return all.isEmpty ? null : all.single.position;
}

const _small = Size(360, 640);
const _short = Size(360, 560);

/// The board of [night] on a phone of [size], its card opened by its news or by a tap.
Future<void> _open(
  WidgetTester tester,
  Map<String, dynamic> night,
  Size size, {
  required double scale,
  required bool told,
}) async {
  final h = BoardHarness(
    turnOver(night),
    learned: Cue.values.toSet(),
    dress: Dress.paper,
  )..told = false;
  await h.pump(tester);
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pump();
  if (told) {
    h.told = true;
    await tester.pumpWidget(h.build());
  } else {
    await pressLikeAFinger(tester, find.byType(OwnNightCard));
  }
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  expect(_card, findsOneWidget);
}

Future<void> _drag(WidgetTester tester, double by) async {
  final finger = await tester.startGesture(tester.getCenter(_card));
  await tester.pump(const Duration(milliseconds: 20));
  for (var i = 0; i < 20; i++) {
    await finger.moveBy(Offset(0, by / 20));
    await tester.pump(const Duration(milliseconds: 5));
  }
  await finger.up();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  for (final told in [true, false]) {
    final how = told ? 'opened by its news' : 'opened at a tap';
    testWidgets('$how, at twice the text: slid to its last line it stays '
        'there, and a touch puts it away', (tester) async {
      var slides = 0;
      for (final MapEntry(key: night, value: me) in _nights.entries) {
        await _open(tester, me(), _short, scale: 2, told: told);
        final slide = _slide(tester);
        if (slide != null && slide.maxScrollExtent > 0) {
          slides++;
          await _drag(tester, -900);
          expect(_card, findsOneWidget, reason: night);
          expect(slide.pixels, slide.maxScrollExtent, reason: night);
          await _drag(tester, 60);
          expect(_card, findsOneWidget, reason: night);
        }
        await pressAtLikeAFinger(tester, tester.getCenter(_card));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(_card, findsNothing, reason: night);
      }
      expect(slides, greaterThan(0));
    });

    testWidgets('$how, at normal text: nothing slides, and a drag is a touch', (
      tester,
    ) async {
      for (final night in ['seer', 'robber', 'villager']) {
        await _open(tester, _nights[night]!(), _small, scale: 1, told: told);
        expect(_slide(tester)?.maxScrollExtent ?? 0, 0, reason: night);
        await _drag(tester, -200);
        expect(_card, findsNothing, reason: night);
      }
    });
  }

  testWidgets('at 360x640 and twice the text every card is whole', (
    tester,
  ) async {
    for (final MapEntry(key: night, value: me) in _nights.entries) {
      await _open(tester, me(), _small, scale: 2, told: true);
      expect(_slide(tester)?.maxScrollExtent ?? 0, 0, reason: night);
    }
  });

  testWidgets('beside the card a touch puts it away at once', (tester) async {
    await _open(tester, _nights['robber']!(), _short, scale: 2, told: true);
    final finger = await tester.startGesture(const Offset(4, 300));
    await tester.pump();
    await tester.pump();
    expect(_card, findsNothing);
    await finger.up();
    await tester.pump();
  });
}
