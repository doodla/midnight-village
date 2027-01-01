import '../../core/perf/field_pacing.dart';
import '../../core/perf/perf_env.dart';
import '../../core/update/build_id.dart';
import 'speed_script.dart';

/// One play of the recorded game.
class SpeedRound {
  const SpeedRound({
    required this.moments,
    required this.restless,
    required this.picturesReady,
    required this.missed,
  });

  final Map<Moment, PaceStats> moments;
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
    required this.reducedMotion,
    required this.textScale,
    Map<String, Object?>? phone,
  }) : phone = phone ?? perfEnvironment();

  /// Points of smoothness within which two results are not told apart. Between
  /// three like runs in the lab the whole run moved by up to 8, a single moment
  /// by up to 15. To be set again from the phone's runs.
  static const tooClose = 10;

  final List<SpeedRound> rounds;
  final double period;

  /// Which run since the page opened.
  final int run;

  /// What the phone had kept (`visitFacts`), read before the first round.
  final Map<String, Object?> visit;
  final Map<String, Object?> phone;

  /// The phone asks for no animations: what is left to measure is a few
  /// pictures, so there is no score.
  final bool reducedMotion;

  /// How much larger than usual the phone asks words to be.
  final double textScale;

  /// Whether the phone had the game's code; null where it cannot be told.
  bool? get gameKept => visit['code_kept'] as bool?;

  Iterable<({int round, Moment moment, PaceStats stats})> get _all sync* {
    for (final (index, round) in rounds.indexed) {
      for (final MapEntry(:key, :value) in round.moments.entries) {
        yield (round: index + 1, moment: key, stats: value);
      }
    }
  }

  Iterable<({int round, Moment moment, PaceStats stats})> get _measured =>
      _all.where((one) => share(one.stats) != null);

  /// A moment of some round has no pictures.
  bool get incomplete => _measured.length < _all.length;

  /// Of 100 sixtieths of a second with something moving, how many had their
  /// picture; null where that is not the score of the whole run.
  int? get smooth => reducedMotion || incomplete
      ? null
      : percent(_all.map((one) => one.stats), PaceStats.sixty);

  /// The share of [stats]' slots of [length] a picture came in; null where
  /// nothing moved.
  static int? percent(Iterable<PaceStats> stats, double length) {
    final slots = stats.map((one) => one.slots[length]).nonNulls;
    final due = slots.fold(0, (sum, one) => sum + one.due);
    final missed = slots.fold(0, (sum, one) => sum + one.missed);
    return due == 0 ? null : (100 * (due - missed)) ~/ due;
  }

  /// The moment of one round with the lowest share; of equals, the one with
  /// the longest pause. Null where nothing was measured.
  ({int round, Moment moment, PaceStats stats})? get worst {
    final measured = _measured.toList();
    if (measured.isEmpty) return null;
    return measured.reduce((a, b) {
      final more = share(b.stats)! - share(a.stats)!;
      if (more != 0) return more < 0 ? b : a;
      return b.stats.worst > a.stats.worst ? b : a;
    });
  }

  static int? share(PaceStats stats) => percent([stats], PaceStats.sixty);

  /// Seconds as they are read: 0.02, 0.2, 1.3.
  static String seconds(double ms) =>
      (ms / 1000).toStringAsFixed(ms < 100 ? 2 : 1);

  Map<String, Object?> toJson() {
    final agent = '${phone['agent'] ?? ''}';
    final worst = this.worst;
    return {
      'v': 2,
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
      'reduced_motion': reducedMotion,
      'text_scale': textScale,
      'run_since_open': run,
      'visit': visit,
      'smooth': smooth,
      'worst': worst == null
          ? null
          : {
              'round': worst.round,
              'moment': worst.moment.name,
              'smooth': share(worst.stats),
              'ms': worst.stats.worst.round(),
            },
      'rounds': [
        for (final round in rounds)
          {
            'pictures_ready_before_deal': round.picturesReady,
            'moments': {
              for (final MapEntry(:key, :value) in round.moments.entries)
                key.name: _count(value),
            },
            if (round.restless.isNotEmpty)
              'never_still': [for (final moment in round.restless) moment.name],
            if (round.missed.isNotEmpty) 'not_recorded': round.missed,
          },
      ],
      'notes': _notes,
    };
  }

  Map<String, Object?> _count(PaceStats stats) => {
    'smooth': percent([stats], PaceStats.sixty),
    'smooth_own_rate': percent([stats], period),
    'pictures': stats.pictures,
    'due': stats.due,
    'missed': stats.missed,
    'moving_ms': stats.ms.round(),
    'longest_gap_ms': stats.worst.round(),
    'late': stats.late,
    'late_page': stats.page,
    'late_drawing': stats.drawing,
    'over_50_ms': stats.over50,
    'over_100_ms': stats.over100,
  };

  static const _notes = [
    'Four moments only, not the whole game. smooth is null where animations '
        'are off or a moment had no pictures.',
    'A picture counts when it is handed over to the screen, not when it is '
        'on the glass.',
    'Both rounds start as on a new phone. Round 2 keeps the pictures and '
        'effects of round 1.',
    'The start makes the secret cards\' pictures ready before the deal, as '
        'the live start does. No effect is warmed.',
    'Chrome\'s own store of compiled effects cannot be seen from a page: '
        'round 1 may not be cold.',
    'smooth: of the 60ths of a second with something moving, the share that '
        'had a picture; smooth_own_rate: the same at screen_hz.',
    'Low smooth with pictures near due means uneven drawing times, not '
        'missing pictures.',
    'late: a gap over 25 ms; late_page and late_drawing: our code, or the '
        'drawing, took over 16.7 ms. Both can be true.',
    'Two results within $tooClose points of each other are too close to call.',
  ];
}
