import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';

// The ground of a screen in a change (`ChangeScope.ground`) tells what paints
// it only when its ink changes: gone, a folded screen is not painted again.

const _change = PhaseChange(
  'ground',
  lasts: Duration(milliseconds: 100),
  beats: [
    Beat.leave(length: Duration(milliseconds: 40), parts: [ScreenPart.ground]),
    Beat.land(
      at: Duration(milliseconds: 60),
      length: Duration(milliseconds: 40),
      parts: [ScreenPart.ground],
    ),
  ],
);

void main() {
  for (final (leaving, still, from, to) in [
    (true, [0.5, 0.7, 1.0], 1.0, 0.0),
    (false, [0.1, 0.3, 0.5], 0.0, 1.0),
  ]) {
    testWidgets('the ground ${leaving ? 'gone' : 'not yet there'} is not told '
        'of the clock', (tester) async {
      final clock = AnimationController(vsync: tester);
      addTearDown(clock.dispose);
      final ground = ChangeScope(
        change: _change,
        clock: clock,
        leaving: leaving,
        child: const SizedBox(),
      ).ground!;
      var told = 0;
      void listen() => told++;
      ground.addListener(listen);
      addTearDown(() => ground.removeListener(listen));
      expect(ground.value, from);
      clock.value = still.first;
      final before = told;
      still.skip(1).forEach((t) => clock.value = t);
      expect(told, before);
      if (!leaving) clock.value = 0.8;
      expect(told, greaterThan(0));
      clock.value = 1;
      expect(ground.value, to);
    });
  }
}
