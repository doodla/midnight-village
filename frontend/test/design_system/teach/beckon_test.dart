import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/teach/beckon.dart';

import '../../helpers/finger.dart';

// The one thing left to press asks twice when it is left alone, and never
// again until it asks for something else.
void main() {
  const thing = Key('thing');

  Future<void> pump(
    WidgetTester tester, {
    bool on = true,
    Object ask = 'Cleo',
    bool still = false,
  }) => tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Align(
        child: Beckon(
          on: on,
          ask: ask,
          child: const SizedBox(key: thing, width: 100, height: 48),
        ),
      ),
    ),
  );

  /// How often [thing] rises in the next [seconds].
  Future<int> rises(WidgetTester tester, int seconds) async {
    final rest = tester.getTopLeft(find.byKey(thing)).dy;
    var up = false, count = 0;
    for (var ms = 0; ms < seconds * 1000; ms += 20) {
      await tester.pump(const Duration(milliseconds: 20));
      final now = tester.getTopLeft(find.byKey(thing)).dy < rest - 1;
      if (now && !up) count++;
      up = now;
    }
    expect(tester.getTopLeft(find.byKey(thing)).dy, rest);
    return count;
  }

  testWidgets('left alone it beckons twice, then rests', (tester) async {
    await pump(tester);
    expect(await rises(tester, 2), 0, reason: 'who presses in time sees none');
    expect(await rises(tester, 30), Beckon.times);
  });

  testWidgets('a phone that slept over some beckons still stops', (
    tester,
  ) async {
    await runZoned(
      () => pump(tester),
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (self, parent, zone, period, run) {
          late final Timer woken;
          return woken = _Woken(
            parent.createPeriodicTimer(zone, period, (_) => run(woken)),
          );
        },
      ),
    );
    expect(await rises(tester, 30), Beckon.times);
  });

  testWidgets('put away it is still, looked at again it starts afresh', (
    tester,
  ) async {
    void goes(List<AppLifecycleState> states) =>
        states.forEach(tester.binding.handleAppLifecycleStateChanged);
    await pump(tester);
    goes([AppLifecycleState.inactive, AppLifecycleState.hidden]);
    await tester.pump(const Duration(seconds: 30));
    goes([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    expect(await rises(tester, 30), Beckon.times);
  });

  testWidgets('it starts afresh for another name, not for a rebuild', (
    tester,
  ) async {
    await pump(tester);
    expect(await rises(tester, 10), 2);
    await pump(tester);
    expect(await rises(tester, 10), 0);
    await pump(tester, ask: 'Ben');
    expect(await rises(tester, 10), 2);
  });

  testWidgets('risen, it is pressed where it rests', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      Align(
        child: Beckon(
          on: true,
          ask: 'Cleo',
          child: GestureDetector(
            key: thing,
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox(width: 100, height: 48),
          ),
        ),
      ),
    );
    final rest = tester.getRect(find.byKey(thing));
    await tester.pump(Beckon.idle);
    await tester.pump();
    await tester.pump(Beckon.each ~/ 2);
    expect(tester.getRect(find.byKey(thing)).top, lessThan(rest.top - 4));
    await pressAtLikeAFinger(tester, rest.bottomCenter - const Offset(0, 1));
    expect(taps, 1);
  });

  testWidgets('pressed, or with reduced motion, it is still', (tester) async {
    await pump(tester);
    await pump(tester, on: false);
    expect(await rises(tester, 10), 0);
    await pump(tester, still: true);
    expect(await rises(tester, 10), 0);
  });
}

/// A timer whose [tick] has leapt over the beats a sleeping phone missed.
class _Woken implements Timer {
  _Woken(this._timer);
  final Timer _timer;

  @override
  int get tick => _timer.tick + 5;
  @override
  bool get isActive => _timer.isActive;
  @override
  void cancel() => _timer.cancel();
}
