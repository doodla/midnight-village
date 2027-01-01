import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

import '../../helpers/pump_skinned.dart';
import '../../helpers/still_screen.dart' show recordWork;

// On the web any frame draws the whole screen, and the clock's number
// drops every second: a candle that glides over `Motion.settle` for a move
// of a hundredth of a point costs about 16 whole-screen draws a second for
// nothing. A step under `ClockCandle.glideFromPixels` is drawn at once; a
// larger one glides as it always did.

final _skin = SkinId.fallback.skin;

/// The share that moves the candle by [pixels] device pixels at [ratio].
double _stepOf(double pixels, double ratio) =>
    pixels / (ClockCandle.movedBy(_skin, 0, 1) * ratio);

/// Read the picture's actual scale about the wick, including paint motion.
double _flameScale(WidgetTester tester) {
  final image = find.descendant(
    of: find.byKey(const ValueKey(ClockCandlePart.flame)),
    matching: find.byType(Image),
  );
  final candle = tester.renderObject(find.byType(ClockCandle));
  return tester.renderObject(image).getTransformTo(candle).storage[0];
}

Future<ValueNotifier<double>> _pump(
  WidgetTester tester,
  double share, {
  double ratio = 1,
  bool reduceMotion = false,
}) async {
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
  final shown = ValueNotifier(share);
  await pumpSkinned(
    tester,
    ValueListenableBuilder<double>(
      valueListenable: shown,
      builder: (context, share, _) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: ClockCandle(share: share),
      ),
    ),
  );
  await tester.pump();
  return shown;
}

void main() {
  test('the step is a named value of one device pixel', () {
    expect(ClockCandle.glideFromPixels, 1.0);
  });

  test('movedBy is the far end of the candle that moves, in points', () {
    expect(ClockCandle.movedBy(_skin, 0.4, 0.4), 0);
    expect(
      ClockCandle.movedBy(_skin, 0.2, 0.7),
      ClockCandle.movedBy(_skin, 0.7, 0.2),
    );
    expect(
      ClockCandle.movedBy(_skin, 0, 1),
      greaterThan(ClockCandle.movedBy(_skin, 0, 0.5)),
    );
    expect(
      ClockCandle.movedBy(_skin, 0, 1),
      lessThan(_skin.parts.clockCandle),
      reason: 'the whole burn stays inside the candle',
    );
  });

  testWidgets('a step under a device pixel is drawn in one frame and no more', (
    tester,
  ) async {
    final share = await _pump(tester, 0.5);
    final next = 0.5 - _stepOf(0.5, 1);
    share.value = next;
    await tester.pump();
    expect(
      tester.binding.hasScheduledFrame,
      isFalse,
      reason: 'the one frame drew it; nothing glides on',
    );
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
    expect(_flameScale(tester), closeTo(ClockCandle.flameScale(next), 1e-9));
  });

  testWidgets('every tick of a long stage is one frame', (tester) async {
    final share = await _pump(tester, 1);
    for (var second = 1; second <= 10; second++) {
      share.value = 1 - second / 180;
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse, reason: '$second s');
    }
  });

  testWidgets('ticks and glides rebuild nothing inside the candle, and a '
      'sharper screen still gets sharper pictures', (tester) async {
    final share = await _pump(tester, 1);
    final pictures = find.descendant(
      of: find.byType(ClockCandle),
      matching: find.byType(Image),
    );
    List<Image> cuts() => tester.widgetList<Image>(pictures).toList();
    // Wait for real asset I/O so a decode cannot be counted as animation.
    await tester.runAsync(
      () => Future.wait([
        for (final e in pictures.evaluate())
          precacheImage((e.widget as Image).image, e),
      ]),
    );
    await tester.pump();
    final first = cuts();
    expect(first, hasLength(2));
    final motion = await recordWork(() async {
      share.value -= 1 / 180;
      await tester.pump();
      share.value = 0.4;
      await tester.pump();
      await tester.pump(Motion.settle ~/ 2);
      await tester.pump(Motion.settle);
    });
    expect(
      motion.rebuilt.where(
        (e) => e.findAncestorWidgetOfExactType<ClockCandle>() != null,
      ),
      isEmpty,
    );
    expect(cuts(), orderedEquals(first));
    expect(_flameScale(tester), closeTo(ClockCandle.flameScale(.4), 1e-9));
    tester.view.devicePixelRatio = 4;
    await tester.pump();
    final sharp = cuts();
    for (final (i, image) in first.indexed) {
      expect(sharp[i].image, isNot(equals(image.image)));
      expect(sharp[i].width, image.width);
      expect(sharp[i].height, image.height);
    }
  });

  testWidgets('a step of a device pixel or more glides over Motion.settle', (
    tester,
  ) async {
    final share = await _pump(tester, 0.5);
    final next = 0.5 - _stepOf(3, 1);
    share.value = next;
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump(Motion.settle ~/ 2);
    final mid = _flameScale(tester);
    expect(mid, lessThan(ClockCandle.flameScale(0.5)));
    expect(mid, greaterThan(ClockCandle.flameScale(next)));
    await tester.pump(Motion.settle);
    expect(_flameScale(tester), closeTo(ClockCandle.flameScale(next), 1e-9));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the same step is judged in device pixels: it glides on a '
      'sharper screen', (tester) async {
    final step = _stepOf(0.5, 1);
    final low = await _pump(tester, 0.5, ratio: 1);
    low.value = 0.5 - step;
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: '0.5 px');
    await tester.pumpWidget(const SizedBox());
    final high = await _pump(tester, 0.5, ratio: 4);
    high.value = 0.5 - step;
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue, reason: '2 px');
    await tester.pump(Motion.settle);
  });

  testWidgets('a short stage glides: a tick of a ten-second timer', (
    tester,
  ) async {
    final share = await _pump(tester, 1);
    share.value = 0.9;
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump(Motion.settle);
  });

  testWidgets('reduce motion draws any step at once, as before', (
    tester,
  ) async {
    final share = await _pump(tester, 0.9, reduceMotion: true);
    share.value = 0.1;
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(_flameScale(tester), closeTo(ClockCandle.flameScale(0.1), 1e-9));
  });

  testWidgets('a small step while a glide is under way measures from where '
      'the candle is drawn', (tester) async {
    final share = await _pump(tester, 1);
    share.value = 0.5;
    await tester.pump();
    await tester.pump(Motion.settle ~/ 8);
    final drawn = _flameScale(tester);
    share.value = 0.5 + _stepOf(0.5, 1);
    await tester.pump();
    expect(
      SchedulerBinding.instance.transientCallbackCount,
      greaterThan(0),
      reason: 'the target is under a pixel from 0.5 but far from the candle',
    );
    expect(_flameScale(tester), closeTo(drawn, 1e-6));
    await tester.pump(Motion.settle);
  });

  testWidgets('movedBy is never less than the drawn candle moves', (
    tester,
  ) async {
    final share = await _pump(tester, 0.8);
    Rect wax() =>
        tester.getRect(find.byKey(const ValueKey(ClockCandlePart.wax)));
    Rect flame() => tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey(ClockCandlePart.flame)),
        matching: find.byType(Image),
      ),
    );
    double far(Rect a, Rect b) => [
      (a.left - b.left).abs(),
      (a.top - b.top).abs(),
      (a.right - b.right).abs(),
      (a.bottom - b.bottom).abs(),
    ].reduce((x, y) => x > y ? x : y);
    final (wax0, flame0) = (wax(), flame());
    share.value = 0.3;
    await tester.pumpAndSettle();
    final moved = [
      far(wax0, wax()),
      far(flame0, flame()),
    ].reduce((x, y) => x > y ? x : y);
    expect(
      ClockCandle.movedBy(_skin, 0.8, 0.3),
      greaterThanOrEqualTo(moved - 1e-9),
    );
  });
}
