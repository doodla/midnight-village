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
    this.touched = const [false],
  });

  final Map<Moment, PaceStats> moments;
  final Set<Moment> restless;

  /// Pictures already decoded as the deal began.
  final int picturesReady;

  /// Requests the recording has no answer for.
  final List<String> missed;

  /// By game, the first four's and then the rest's: a finger that is not the
  /// run's own was on the glass.
  final List<bool> touched;

  /// This round with the moments of [rest], played in a game of their own.
  SpeedRound and(SpeedRound rest) => SpeedRound(
    moments: {...moments, ...rest.moments},
    restless: {...restless, ...rest.restless},
    picturesReady: picturesReady,
    missed: [...missed, ...rest.missed],
    touched: [...touched, ...rest.touched],
  );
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
    this.stopped,
    Map<String, Object?>? phone,
  }) : phone = phone ?? perfEnvironment();

  /// Points within which two scores of the first four are not told apart, and
  /// two shares of one of those moments. Between three like runs in the lab
  /// that score moved by up to 8, a single moment by up to 15. How far the
  /// whole score moves, or a later moment, is not measured. To be set again
  /// from the phone's runs.
  static const tooClose = 10, momentTooClose = 15;

  /// Changes when results before and after it are not comparable.
  static const version = 4;

  final List<SpeedRound> rounds;

  /// Why the rest of the game was not played to its end, or null: the rounds
  /// have what was measured before.
  final SpeedHalt? stopped;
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

  /// Of 100 sixtieths of a second with something moving, how many had their
  /// picture; null where a moment has none, the run stopped or the animations
  /// are off.
  int? get smooth => stopped == null ? _score(_all) : null;

  /// The same of [Moment.firstFour] alone: what a run was before the rest of
  /// the game was measured too.
  int? get firstFour =>
      _score(_all.where((one) => Moment.firstFour.contains(one.moment)));

  int? _score(Iterable<({int round, Moment moment, PaceStats stats})> of) =>
      reducedMotion || of.any((one) => share(one.stats) == null)
      ? null
      : percent(of.map((one) => one.stats), PaceStats.sixty);

  /// The share of [stats]' slots of [length] a picture came in; null where
  /// nothing moved.
  static int? percent(Iterable<PaceStats> stats, double length) {
    final slots = stats.map((one) => one.slots[length]).nonNulls;
    final due = slots.fold(0, (sum, one) => sum + one.due);
    final missed = slots.fold(0, (sum, one) => sum + one.missed);
    return due == 0 ? null : (100 * (due - missed)) ~/ due;
  }

  /// The moment of one round with the lowest share; of equals, the one with
  /// the longest pause. Null where nothing was measured or the animations are
  /// off.
  ({int round, Moment moment, PaceStats stats})? get worst {
    final measured = _all.where((one) => share(one.stats) != null).toList();
    if (reducedMotion || measured.isEmpty) return null;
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

  /// How to read it. A picture counts when it is handed over to the screen, not
  /// when it is on the glass.
  ///
  /// - `smooth`, and `first_four`, which is what `smooth` was in `"v": 2`: null
  ///   where the animations are off or a moment had no pictures. `worst`: null
  ///   where they are off. `stopped`: why the rest was not played to its end;
  ///   `smooth` is null then, and `first_four` stands.
  /// - Before `"v": 4` the run's own finger let a picture come only every second
  ///   turn of the screen: the `scroll`, `drag` and `board` of those runs, and
  ///   so their `smooth`, are not to be set beside later ones.
  /// - `touched`: one for each game of the round, the first four's and then the
  ///   rest's.
  /// - A moment's numbers stand in the order of `columns`. `smooth_own_rate`:
  ///   the share at `screen_hz`. `late`: a gap over 25 ms. `late_page` and
  ///   `late_drawing`: our code, or the drawing, took over 16.7 ms; both can be
  ///   true. Low `smooth` with `pictures` near `due` means uneven drawing times,
  ///   not missing pictures.
  /// - `never_still`: moments cut off while something still moved.
  ///   `not_recorded`: requests the recording has no answer for.
  /// - Round 2 keeps the pictures and effects of round 1. The start makes the
  ///   secret cards' pictures ready before the deal, as the live start does, and
  ///   warms no effect. Chrome's own store of compiled effects cannot be seen
  ///   from a page: round 1 may not be cold. Round 1 of the seven moments after
  ///   the first four comes after two games, which have already loaded the table
  ///   and the night board.
  Map<String, Object?> toJson() {
    final worst = this.worst;
    return {
      ...facts(
        phone: phone,
        period: period,
        reducedMotion: reducedMotion,
        textScale: textScale,
      ),
      'run_since_open': run,
      'visit': visit,
      if (stopped case final stopped?) 'stopped': '$stopped',
      'smooth': smooth,
      'first_four': firstFour,
      'worst': worst == null
          ? null
          : {
              'round': worst.round,
              'moment': worst.moment.name,
              'smooth': share(worst.stats),
              'ms': worst.stats.worst.round(),
            },
      'columns': columns,
      'rounds': [
        for (final round in rounds)
          {
            'touched': round.touched,
            'pictures_ready_before_deal': round.picturesReady,
            'moments': {
              for (final MapEntry(:key, :value) in round.moments.entries)
                key.name: count(value, period),
            },
            if (round.restless.isNotEmpty)
              'never_still': [for (final moment in round.restless) moment.name],
            if (round.missed.isNotEmpty)
              'not_recorded': {...round.missed}.toList(),
          },
      ],
      'notes': 'frontend/lib/features/speed/speed_result.dart',
    };
  }

  /// What the copied text says first, of the test and the phone.
  static Map<String, Object?> facts({
    required Map<String, Object?> phone,
    required double period,
    required bool reducedMotion,
    required double textScale,
  }) {
    final agent = '${phone['agent'] ?? ''}';
    return {
      'v': version,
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
    };
  }

  static const columns = [
    'smooth',
    'smooth_own_rate',
    'pictures',
    'due',
    'missed',
    'moving_ms',
    'longest_gap_ms',
    'late',
    'late_page',
    'late_drawing',
    'over_50_ms',
    'over_100_ms',
  ];

  /// [stats] in the order of [columns], on a screen whose turn is [period] ms.
  static List<int?> count(PaceStats stats, double period) => [
    share(stats),
    percent([stats], period),
    stats.pictures,
    stats.due,
    stats.missed,
    stats.ms.round(),
    stats.worst.round(),
    stats.late,
    stats.page,
    stats.drawing,
    stats.over50,
    stats.over100,
  ];
}
