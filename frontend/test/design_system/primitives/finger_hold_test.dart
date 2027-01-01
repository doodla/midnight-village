import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/finger_hold.dart';

/// A part that takes a tap and a hold, as a role card does.
class _Part {
  final taps = <String>[];

  Widget build() => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          TapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                TapGestureRecognizer.new,
                (r) => r.onTap = () => taps.add('tap'),
              ),
          FingerTimedLongPress:
              GestureRecognizerFactoryWithHandlers<FingerTimedLongPress>(
                () => FingerTimedLongPress(duration: _hold),
                (r) => r.onLongPress = () => taps.add('hold'),
              ),
        },
        child: const SizedBox.square(dimension: 100),
      ),
    ),
  );
}

const _hold = Duration(milliseconds: 300);

/// A finger down (10 s by its own clock) on a page then kept busy past the
/// hold: the hold's timer runs 100 ms late, then the first frame after it.
Future<TestPointer> _blockedPast(WidgetTester tester) async {
  final finger = TestPointer(5);
  final at = tester.getCenter(find.byType(RawGestureDetector));
  await tester.sendEventToBinding(
    finger.down(at, timeStamp: const Duration(seconds: 10)),
  );
  (tester.binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(
    _hold + const Duration(milliseconds: 100),
  );
  await tester.pump(Duration.zero);
  return finger;
}

/// A finger down on a page busy drawing the press until [free] before the hold:
/// the hold's timer then runs on time, and a frame with it.
Future<TestPointer> _blockedUntilJustBefore(
  WidgetTester tester, {
  Duration free = const Duration(milliseconds: 10),
}) async {
  final finger = TestPointer(5);
  final at = tester.getCenter(find.byType(RawGestureDetector));
  await tester.sendEventToBinding(
    finger.down(at, timeStamp: const Duration(seconds: 10)),
  );
  (tester.binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(
    _hold - free,
  );
  await tester.pump(Duration.zero);
  await tester.pump(free);
  return finger;
}

/// The page busy for half a second (a slow phone's frame) while a hold
/// listens for a lift, then its late timer.
Future<void> _blockWhileListening(WidgetTester tester) async {
  (tester.binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(
    const Duration(milliseconds: 500),
  );
  await tester.pump(Duration.zero);
}

/// A finger down at [downAt] and up at [upAt] by its own clock, handled by
/// a phone too busy to run a timer in between: one late frame, and no time
/// passes for the app.
Future<void> _busyPress(
  WidgetTester tester, {
  required Duration downAt,
  required Duration upAt,
}) async {
  final finger = TestPointer(5);
  final at = tester.getCenter(find.byType(RawGestureDetector));
  await tester.sendEventToBinding(finger.down(at, timeStamp: downAt));
  tester.binding.scheduleFrame();
  await tester.pump();
  await tester.sendEventToBinding(finger.up(timeStamp: upAt));
  await tester.pump();
}

void main() {
  group('a hold is timed from the finger', () {
    testWidgets('held past the hold by its own clock: a hold, never a tap, '
        'though the app could not run its timer', (tester) async {
      final part = _Part();
      await tester.pumpWidget(part.build());

      await _busyPress(
        tester,
        downAt: const Duration(seconds: 10),
        upAt: const Duration(seconds: 10, milliseconds: 1600),
      );

      expect(part.taps, ['hold']);
    });

    testWidgets('lifted before the hold by its own clock: a tap', (
      tester,
    ) async {
      final part = _Part();
      await tester.pumpWidget(part.build());

      await _busyPress(
        tester,
        downAt: const Duration(seconds: 10),
        upAt: const Duration(seconds: 10, milliseconds: 80),
      );

      expect(part.taps, ['tap']);
    });

    testWidgets('a finger still down gets the timer, as before', (
      tester,
    ) async {
      final part = _Part();
      await tester.pumpWidget(part.build());
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(RawGestureDetector)),
      );
      await tester.pump(_hold);
      expect(part.taps, ['hold']);
      await finger.up();
      await tester.pump();
      expect(part.taps, ['hold'], reason: 'once');
    });

    testWidgets('a lift that waits behind a long frame wins over the '
        "hold's timer: a quick touch is a tap", (tester) async {
      // A browser busy drawing a press hands the app its timer and the lift
      // together: the timer runs first, the lift (80 ms by the finger) next.
      final part = _Part();
      await tester.pumpWidget(part.build());
      final finger = TestPointer(5);
      final at = tester.getCenter(find.byType(RawGestureDetector));
      await tester.sendEventToBinding(
        finger.down(at, timeStamp: const Duration(seconds: 10)),
      );
      await tester.binding.delayed(_hold);
      await tester.sendEventToBinding(
        finger.up(timeStamp: const Duration(seconds: 10, milliseconds: 80)),
      );
      await tester.pump();

      expect(part.taps, ['tap']);
    });

    testWidgets('on a page blocked across the hold a lift Chrome hands over '
        'once the page is free still makes a quick touch a tap', (
      tester,
    ) async {
      final part = _Part();
      await tester.pumpWidget(part.build());
      final finger = await _blockedPast(tester);
      await tester.pump(
        FingerTimedLongPress.quiet - const Duration(milliseconds: 1),
      );
      expect(part.taps, isEmpty, reason: 'the timer has run, a lift may come');
      await tester.sendEventToBinding(
        finger.up(timeStamp: const Duration(seconds: 10, milliseconds: 80)),
      );
      await tester.pump(const Duration(seconds: 1));

      expect(part.taps, ['tap']);
    });

    // 30 ms: the page was free a moment before the hold, not long enough.
    for (final free in const [10, 30]) {
      testWidgets('on a page blocked until $free ms before the hold, its timer '
          'on time, a lift kept back still makes a quick touch a tap', (
        tester,
      ) async {
        final part = _Part();
        await tester.pumpWidget(part.build());
        final finger = await _blockedUntilJustBefore(
          tester,
          free: Duration(milliseconds: free),
        );
        expect(part.taps, isEmpty, reason: 'a lift may still come');
        await _blockWhileListening(tester);
        expect(part.taps, isEmpty, reason: 'the next long frame');
        await tester.sendEventToBinding(
          finger.up(timeStamp: const Duration(seconds: 10, milliseconds: 80)),
        );
        await tester.pump(const Duration(seconds: 1));

        expect(part.taps, ['tap']);
      });
    }

    // The press drawn until 255 ms, then a shorter frame inside the last 40 ms:
    // over before the hold, or a little after it.
    for (final block in const [38, 45, 54]) {
      testWidgets('a second frame of $block ms just before the hold keeps a '
          'lift back too: a quick touch is a tap', (tester) async {
        final part = _Part();
        await tester.pumpWidget(part.build());
        final binding = tester.binding as AutomatedTestWidgetsFlutterBinding;
        final finger = TestPointer(5);
        final at = tester.getCenter(find.byType(RawGestureDetector));
        await tester.sendEventToBinding(
          finger.down(at, timeStamp: const Duration(seconds: 10)),
        );
        binding.elapseBlocking(const Duration(milliseconds: 255));
        await tester.pump(Duration.zero);
        await tester.pump(const Duration(milliseconds: 7));
        binding.elapseBlocking(Duration(milliseconds: block));
        await tester.pump(Duration.zero);
        await tester.pump(const Duration(milliseconds: 2));
        expect(part.taps, isEmpty, reason: 'a lift may still come');
        await tester.sendEventToBinding(
          finger.up(timeStamp: const Duration(seconds: 10, milliseconds: 80)),
        );
        await tester.pump(const Duration(seconds: 1));

        expect(part.taps, ['tap']);
      });
    }

    testWidgets('two quick touches in a row are two taps: the first leaves no '
        'timer to the second', (tester) async {
      final part = _Part();
      await tester.pumpWidget(part.build());
      final at = tester.getCenter(find.byType(RawGestureDetector));
      for (final down in const [10000, 10150]) {
        final finger = TestPointer(down);
        await tester.sendEventToBinding(
          finger.down(at, timeStamp: Duration(milliseconds: down)),
        );
        await tester.pump(Duration(milliseconds: down == 10000 ? 80 : 200));
        await tester.sendEventToBinding(
          finger.up(
            timeStamp: Duration(
              milliseconds: down + (down == 10000 ? 80 : 200),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 70));
      }

      expect(part.taps, ['tap', 'tap']);
    });

    testWidgets('on a page blocked until just before the hold a finger still '
        'down holds once the page has been free a moment', (tester) async {
      final part = _Part();
      await tester.pumpWidget(part.build());
      final finger = await _blockedUntilJustBefore(tester);
      await tester.pump(
        FingerTimedLongPress.quiet - const Duration(milliseconds: 10),
      );
      expect(part.taps, ['hold']);
      await tester.sendEventToBinding(
        finger.up(timeStamp: const Duration(seconds: 11)),
      );
      await tester.pump();
      expect(part.taps, ['hold'], reason: 'once');
    });

    testWidgets('a lift with no times just before the hold, on a page that was '
        'blocked, is a tap', (tester) async {
      final part = _Part();
      await tester.pumpWidget(part.build());
      final finger = TestPointer(5);
      final at = tester.getCenter(find.byType(RawGestureDetector));
      await tester.sendEventToBinding(finger.down(at));
      (tester.binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(
        _hold - const Duration(milliseconds: 10),
      );
      await tester.pump(Duration.zero);
      await tester.sendEventToBinding(finger.up());
      await tester.pump(const Duration(seconds: 1));

      expect(part.taps, ['tap']);
    });

    testWidgets('on a page blocked across the hold a finger still down holds '
        'once the page has been free a moment, whatever frames it draws', (
      tester,
    ) async {
      final part = _Part();
      await tester.pumpWidget(part.build());
      final finger = await _blockedPast(tester);
      expect(part.taps, isEmpty);
      // One frame of a slow phone, not four of them.
      await tester.pump(FingerTimedLongPress.quiet);
      expect(part.taps, ['hold']);
      await tester.sendEventToBinding(
        finger.up(timeStamp: const Duration(seconds: 11)),
      );
      await tester.pump();
      expect(part.taps, ['hold'], reason: 'once');
    });

    testWidgets('a page blocked again while it listens listens again: a lift '
        'kept back through every block still makes a tap', (tester) async {
      final part = _Part();
      await tester.pumpWidget(part.build());
      final finger = await _blockedPast(tester);
      for (var i = 1; i < FingerTimedLongPress.liftFrames; i++) {
        await _blockWhileListening(tester);
        expect(part.taps, isEmpty, reason: 'blocked again, $i');
      }
      await tester.sendEventToBinding(
        finger.up(timeStamp: const Duration(seconds: 10, milliseconds: 80)),
      );
      await tester.pump(const Duration(seconds: 1));

      expect(part.taps, ['tap']);
    });

    testWidgets('a page that is never free holds after four blocks, never '
        'more', (tester) async {
      final part = _Part();
      await tester.pumpWidget(part.build());
      final finger = await _blockedPast(tester);
      for (var i = 0; i < FingerTimedLongPress.liftFrames; i++) {
        expect(part.taps, isEmpty, reason: 'block $i');
        await _blockWhileListening(tester);
      }
      expect(part.taps, ['hold']);
      await tester.sendEventToBinding(
        finger.up(timeStamp: const Duration(seconds: 13)),
      );
      await tester.pump();
    });

    testWidgets('on a page blocked across the hold a lift stamped past it is '
        'a hold at once, no frame waited', (tester) async {
      final part = _Part();
      await tester.pumpWidget(part.build());
      final finger = await _blockedPast(tester);
      await tester.sendEventToBinding(
        finger.up(timeStamp: const Duration(seconds: 10, milliseconds: 350)),
      );

      expect(part.taps, ['hold']);
    });

    testWidgets('a lift with no times after the timer has run stays a hold, '
        'as before', (tester) async {
      final part = _Part();
      await tester.pumpWidget(part.build());
      final finger = TestPointer(5);
      final at = tester.getCenter(find.byType(RawGestureDetector));
      await tester.sendEventToBinding(finger.down(at));
      await tester.binding.delayed(_hold);
      await tester.sendEventToBinding(finger.up());
      await tester.pump();

      expect(part.taps, ['hold']);
    });

    test('times out of order or missing say nothing', () {
      expect(
        fingerTime(const Duration(seconds: 2), const Duration(seconds: 1)),
        Duration.zero,
      );
      expect(fingerTime(Duration.zero, Duration.zero), Duration.zero);
    });
  });
}
