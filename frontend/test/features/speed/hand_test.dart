import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/finger_hold.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/features/speed/hand.dart';

/// The speed run's finger on a phone that takes 600 ms for each picture: its
/// clock, for the 16 ms a picture takes in a test.
double _slowClock(WidgetTester tester) =>
    tester.binding.clock.now().microsecondsSinceEpoch / 1000 * 600 / 16;

void main() {
  late ScrollController scroll;
  late int held, tapped;

  Future<Hand> overCards(WidgetTester tester) async {
    scroll = ScrollController();
    addTearDown(scroll.dispose);
    held = tapped = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ListView.builder(
          controller: scroll,
          itemExtent: 200,
          itemCount: 30,
          itemBuilder: (_, _) => RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: {
              FingerTimedLongPress:
                  GestureRecognizerFactoryWithHandlers<FingerTimedLongPress>(
                    () =>
                        FingerTimedLongPress(duration: HoldToReveal.holdDelay),
                    (press) => press.onLongPressStart = (_) => held++,
                  ),
            },
            child: GestureDetector(onTap: () => tapped++),
          ),
        ),
      ),
    );
    return Hand(now: () => _slowClock(tester), onMoved: (_) {});
  }

  // The finger comes down after one picture and is up after the next.
  Future<void> touchAndLift(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
  }

  testWidgets('a stroke over cards scrolls them on a very slow phone', (
    tester,
  ) async {
    final hand = await overCards(tester);
    final stroke = hand.stroke(
      (part) => Offset(400, 420 - 240 * part * part),
      const Duration(milliseconds: 250),
    );
    await touchAndLift(tester);
    await stroke;
    await tester.pumpAndSettle();

    expect((held, tapped), (0, 0));
    expect(scroll.offset, greaterThan(200));
  });

  testWidgets('a tap on a card is no hold on a very slow phone', (
    tester,
  ) async {
    final tap = (await overCards(tester)).tap(const Offset(400, 300));
    await touchAndLift(tester);
    await tap;
    await tester.pumpAndSettle();

    expect((held, tapped), (0, 1));
  });
}
