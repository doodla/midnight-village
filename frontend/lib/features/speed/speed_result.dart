import '../../core/perf/perf_env.dart';
import '../../core/update/build_id.dart';
import 'speed_script.dart';
import 'speed_stats.dart';

/// One play of the recorded game.
class SpeedRound {
  const SpeedRound({
    required this.moments,
    required this.restless,
    required this.picturesReady,
    required this.missed,
  });

  final Map<Moment, SpeedStats> moments;
  final Set<Moment> restless;

  /// Pictures already decoded as the deal began.
  final int picturesReady;

  /// Requests the recording has no answer for.
  final List<String> missed;
}

/// What one run measured, for the result page and to be copied.
class SpeedResult {
  SpeedResult({
    required this.rounds,
    required this.period,
    required this.run,
    required this.visit,
    Map<String, Object?>? phone,
  }) : phone = phone ?? perfEnvironment();

  final List<SpeedRound> rounds;
  final double period;

  /// Which run since the page opened.
  final int run;

  /// What the phone had kept (`visitFacts`), read before the first round.
  final Map<String, Object?> visit;
  final Map<String, Object?> phone;

  bool get gameKept => visit['code_kept'] == true;

  Iterable<({int round, Moment moment, SpeedStats stats})> get _all sync* {
    for (final (index, round) in rounds.indexed) {
      for (final MapEntry(:key, :value) in round.moments.entries) {
        yield (round: index + 1, moment: key, stats: value);
      }
    }
  }

  int get smooth {
    final moving = _all.fold(0.0, (sum, one) => sum + one.stats.ms);
    final stood = _all.fold(0.0, (sum, one) => sum + one.stats.stood);
    return moving == 0 ? 0 : (100 * (1 - stood / moving)).floor();
  }

  ({int round, Moment moment, SpeedStats stats}) get worst =>
      _all.reduce((a, b) => b.stats.worst > a.stats.worst ? b : a);

  /// Seconds as they are read: 0.02, 0.2, 1.3.
  static String seconds(double ms) =>
      (ms / 1000).toStringAsFixed(ms < 100 ? 2 : 1);

  Map<String, Object?> toJson() {
    final agent = '${phone['agent'] ?? ''}';
    return {
      'v': 1,
      'commit': BuildId.mine,
      for (final name in const [
        'renderer',
        'isolated',
        'fallback',
        'pixel_ratio',
        'screen',
        'window',
        'cores',
        'memory_gb',
      ])
        name: ?phone[name],
      'browser': RegExp(
        r'(?:Chrome|Firefox|Version)/[\d.]+',
      ).stringMatch(agent),
      'android': agent.contains('Android'),
      'screen_hz': (1000 / period).round(),
      'run_since_open': run,
      'visit': visit,
      'smooth': smooth,
      'worst': {
        'round': worst.round,
        'moment': worst.moment.name,
        'ms': worst.stats.worst.round(),
      },
      'rounds': [
        for (final round in rounds)
          {
            'pictures_ready_before_deal': round.picturesReady,
            'moments': {
              for (final MapEntry(:key, :value) in round.moments.entries)
                key.name: value.toJson(),
            },
            if (round.restless.isNotEmpty)
              'never_still': [for (final moment in round.restless) moment.name],
            if (round.missed.isNotEmpty) 'not_recorded': round.missed,
          },
      ],
      'notes': _notes,
    };
  }

  static const _notes = [
    'The start makes the secret cards\' pictures ready before the deal, as '
        'the live start does. No effect is warmed.',
    'Chrome\'s own store of compiled effects cannot be seen from a page: '
        'round 1 may not be cold.',
    'A gap is counted only while something moves: the first picture after a '
        'still screen is in longest_to_make_ms alone.',
    'smooth: moving time less what late pictures stood past 16.7 ms; late is '
        'over 25 ms.',
  ];
}
