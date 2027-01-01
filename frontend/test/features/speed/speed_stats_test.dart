import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/speed/speed_result.dart';
import 'package:midnight_village/features/speed/speed_script.dart';
import 'package:midnight_village/features/speed/speed_stats.dart';

SpeedStats _stats(double period, List<(double, double, double)> pictures) {
  final stats = SpeedStats(period);
  for (final (gap, build, raster) in pictures) {
    stats.add(gap, build: build, raster: raster);
  }
  return stats;
}

SpeedRound _round(Map<Moment, SpeedStats> moments) => SpeedRound(
  moments: moments,
  restless: const {},
  picturesReady: 12,
  missed: const [],
);

void main() {
  test(
    'a faster screen is counted at its own rate and against 60 a second',
    () {
      final stats = _stats(1000 / 120, [
        (8.3, 2, 3),
        (16.7, 2, 12),
        (16.7, 9, 3),
      ]);

      expect(stats.toJson(), containsPair('on_time_own_rate', 33.3));
      expect(stats.toJson(), containsPair('on_time_60', 100.0));
      expect((stats.ourCode, stats.drawn), (1, 1));
      expect(stats.smooth, 100);
    },
  );

  test('a picture that stood long takes its time from "smooth"', () {
    final steady = [for (var i = 0; i < 50; i++) (16.7, 2.0, 5.0)];
    final stats = _stats(1000 / 60, [...steady, (181.7, 2, 170)]);

    // 165 of 1016.7 ms stood still.
    expect(stats.smooth, 83);
    expect(stats.worst, 181.7);
  });

  test('the headline counts both rounds and names the longest stop', () {
    final result = SpeedResult(
      rounds: [
        _round({
          Moment.deal: _stats(16.7, [(200, 2, 190)]),
          Moment.card: _stats(16.7, [(16.7, 2, 5)]),
        }),
        _round({
          Moment.deal: _stats(16.7, [(16.7, 2, 5)]),
        }),
      ],
      period: 16.7,
      run: 1,
      visit: const {'code_kept': true},
      phone: const {
        'agent': 'Mozilla/5.0 (Linux; Android 10; K) Chrome/140.0.0.0 Mobile',
      },
    );

    expect(result.worst.moment, Moment.deal);
    expect(result.smooth, 21);
    expect(SpeedResult.seconds(200), '0.2');
    expect(result.gameKept, isTrue);
    expect(
      result.toJson(),
      allOf(
        containsPair('browser', 'Chrome/140.0.0.0'),
        containsPair('android', true),
        containsPair('screen_hz', 60),
      ),
    );
  });
}
