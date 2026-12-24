import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/step_clock.dart';

void main() {
  testWidgets('a move is a few still pictures: the last at its end, and '
      'between two the phone is asked for nothing', (tester) async {
    final clock = StepClock();
    addTearDown(clock.dispose);
    await tester.pumpWidget(
      FadeTransition(opacity: clock.view, child: const Placeholder()),
    );
    var ended = 0;
    clock.moveTo(1, over: StepClock.step * 12, onEnd: () => ended++);
    expect(clock.value, 0);

    var pictures = 0;
    clock.view.addListener(() => pictures++);
    for (var ms = 0; ms < 1600; ms += 10) {
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(clock.value, 1);
    expect(ended, 1);
    expect(clock.running, isFalse);
    expect(pictures, 12);
  });

  test('no time to move in: it is there at once', () {
    final clock = StepClock(1);
    clock.moveTo(0.4, over: Duration.zero);
    expect((clock.value, clock.running), (0.4, false));
    clock.dispose();
  });

  testWidgets('a new move starts from where it is, and ends the old one', (
    tester,
  ) async {
    final clock = StepClock();
    addTearDown(clock.dispose);
    var ended = false;
    clock.moveTo(1, over: StepClock.step * 4, onEnd: () => ended = true);
    await tester.pump(StepClock.step);
    expect(clock.value, 0.25);
    clock.moveTo(0, over: StepClock.step * 2);
    await tester.pump(StepClock.step);
    expect(clock.value, 0.125);
    await tester.pump(StepClock.step * 6);
    expect((clock.value, ended), (0, false));
  });
}
