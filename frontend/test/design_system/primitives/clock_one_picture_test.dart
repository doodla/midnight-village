import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

import '../../helpers/pump_skinned.dart';

/// A browser waits whole milliseconds: what is left over is cut off, so a
/// timer may fire just before the moment it was set for.
R _asInABrowser<R>(R Function() body) => runZoned(
  body,
  zoneSpecification: ZoneSpecification(
    createTimer: (self, parent, zone, wait, done) => parent.createTimer(
      zone,
      Duration(milliseconds: wait.inMilliseconds),
      done,
    ),
  ),
);

/// Long enough that the candle's step in a second is too small to glide
/// ([ClockCandle.glideFromPixels]).
const _length = 600;

/// A stage of [_length] seconds on a timed screen: its banner, and a word
/// that changes at 0.
class _Stage {
  _Stage(this.tester, {required this.over});

  final WidgetTester tester;

  /// How far past a whole millisecond its end lies, in microseconds.
  final int over;

  late final _deadline = tester.binding.clock.now().add(
    Duration(seconds: 12, microseconds: over),
  );
  final moved = ValueNotifier(0);
  var correction = Duration.zero;
  DateTime? _readAt;
  var _reads = 0;

  /// Two reads are never at the same moment: each is a little later.
  Duration until(DateTime moment) {
    final now = tester.binding.clock.now();
    _reads = now == _readAt ? _reads + 1 : 0;
    _readAt = now;
    return moment.difference(now) +
        correction -
        Duration(microseconds: 30 * _reads);
  }

  int get second => Countdown.secondsFor(until(_deadline));

  late final counting = Countdown.to(
    _deadline,
    until: until,
    startedAt: _deadline.subtract(const Duration(seconds: _length)),
    moved: moved,
  );

  Future<void> show(Countdown countdown) async {
    await pumpSkinned(
      tester,
      DressScope(
        dress: Dress.paper,
        child: Column(
          children: [
            ClockBanner(title: 'The board', countdown: countdown),
            ClockZero(
              countdown: countdown,
              builder: (context, atZero) =>
                  Text(atZero ? 'Time is up' : 'Choose'),
            ),
          ],
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  void expectShown(int second) {
    expect(
      find.text(ClockBanner.format(second), findRichText: true),
      findsOneWidget,
    );
    expect(
      tester.widget<ClockCandle>(find.byType(ClockCandle)).share,
      second / _length,
    );
    expect(find.text(second == 0 ? 'Time is up' : 'Choose'), findsOneWidget);
  }

  /// The frames asked for in [time], by the second each shows: each is
  /// drawn at once, and everything in it shows that second.
  Future<Map<int, int>> frames(Duration time) async {
    final frames = <int, int>{};
    for (var ms = 0; ms < time.inMilliseconds; ms++) {
      await tester.binding.delayed(const Duration(milliseconds: 1));
      if (!tester.binding.hasScheduledFrame) continue;
      await tester.pump();
      final shown = second;
      expectShown(shown);
      frames.update(shown, (n) => n + 1, ifAbsent: () => 1);
    }
    return frames;
  }
}

/// On the web every frame draws the whole screen again, so a second going by
/// asks for one: whatever reads the clock changes in the same frame.
void main() {
  for (final over in const [0, 1, 56, 999]) {
    testWidgets('each second down to 0 asks for one frame, in which the '
        'number, the candle and the word at 0 change together '
        '($over us past the millisecond)', (tester) async {
      await _asInABrowser(() async {
        final stage = _Stage(tester, over: over);
        await stage.show(stage.counting);
        expect(await stage.frames(const Duration(seconds: 13)), {
          for (var second = 11; second >= 0; second--) second: 1,
        });
      });
    });
  }

  testWidgets('the server\'s clock moving asks for one frame, and for one a '
      'second from there', (tester) async {
    await _asInABrowser(() async {
      final stage = _Stage(tester, over: 56);
      await stage.show(stage.counting);
      stage.correction = const Duration(milliseconds: -3300);
      stage.moved.value++;
      expect(await stage.frames(const Duration(seconds: 3)), {
        9: 1,
        8: 1,
        7: 1,
        6: 1,
      });
    });
  });

  testWidgets('a clock held still asks for no frame, and counts on with one '
      'a second', (tester) async {
    await _asInABrowser(() async {
      final stage = _Stage(tester, over: 56);
      await stage.show(stage.counting);
      await stage.show(const Countdown.held(11, share: 11 / _length));
      stage.expectShown(11);
      for (var ms = 0; ms < 2000; ms++) {
        await tester.binding.delayed(const Duration(milliseconds: 1));
        expect(tester.binding.hasScheduledFrame, isFalse);
      }
      await stage.show(stage.counting);
      final first = stage.second;
      stage.expectShown(first);
      expect(await stage.frames(const Duration(seconds: 3)), {
        for (var second = first - 1; second >= first - 3; second--) second: 1,
      });
    });
  });
}
