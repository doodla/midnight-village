import '../../core/perf/field_pacing.dart';

/// A moment's pictures, counted at the phone's own rate as well as against 60
/// a second ([PaceStats]).
class SpeedStats extends PaceStats {
  SpeedStats(this.period);

  /// Between two pictures at the phone's own rate, in ms.
  final double period;

  /// Came by the phone's next turn to show one.
  var onTime = 0;

  /// The time still pictures held the screen past their 60th of a second.
  double stood = 0;

  /// Of the late ones, how many our code and how many the drawing held up
  /// for longer than [period]. Both can be true of one.
  var ourCode = 0;
  var drawn = 0;

  /// The slowest picture from its start to the glass, in ms: the first after
  /// a still screen too, which has no gap to count.
  double longestToMake = 0;

  @override
  void add(double gap, {required double build, required double raster}) {
    super.add(gap, build: build, raster: raster);
    if (gap > PaceStats.lateOver) stood += gap - PaceStats.budget;
    if (gap <= period * 1.5) {
      onTime++;
      return;
    }
    if (build > period) ourCode++;
    if (raster > period) drawn++;
  }

  /// Of 100 parts of the moving time, how many moved as 60 a second does.
  int get smooth => ms == 0 ? 100 : (100 * (1 - stood / ms)).floor();

  Map<String, Object?> toJson() => {
    'smooth': smooth,
    'pictures': pictures,
    'moving_ms': ms.round(),
    'on_time_own_rate': _share(onTime),
    'on_time_60': _share(pictures - late),
    'longest_gap_ms': _tenth(worst),
    'longest_to_make_ms': _tenth(longestToMake),
    'late_own_rate': pictures - onTime,
    'late_our_code': ourCode,
    'late_drawing': drawn,
    'over_50_ms': over50,
    'over_100_ms': over100,
  };

  double? _share(int of) => pictures == 0 ? null : _tenth(100 * of / pictures);

  static double _tenth(double value) => (value * 10).round() / 10;
}
