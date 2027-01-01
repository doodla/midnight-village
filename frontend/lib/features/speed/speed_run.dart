import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../core/perf/field_pacing.dart';
import '../../core/perf/perf_env.dart';
import '../../core/wakelock/wakelock_service.dart';
import '../../design_system/copy/copy.dart';
import 'hand.dart';
import 'page_stub.dart' if (dart.library.js_interop) 'page_web.dart';
import 'recorded_table.dart';
import 'recording.dart';
import 'speed_result.dart';
import 'speed_script.dart';
import 'speed_stats.dart';

sealed class SpeedState {
  const SpeedState();
}

class SpeedWaiting extends SpeedState {
  const SpeedWaiting();
}

/// A round is on: the real app stands over [table].
class SpeedPlaying extends SpeedState {
  const SpeedPlaying(this.table);

  final RecordedTable table;
}

class SpeedDone extends SpeedState {
  const SpeedDone(this.result);

  final SpeedResult result;
}

class SpeedBroken extends SpeedState {
  const SpeedBroken(this.halt);

  final SpeedHalt halt;
}

/// One visit's speed runs: two rounds of the recorded game each.
class SpeedRun extends ValueNotifier<SpeedState> with WidgetsBindingObserver {
  SpeedRun({
    required this.recording,
    required this.picturesReady,
    WakelockService? wakelock,
    this.now = perfNow,
  }) : wakelock = wakelock ?? PluginWakelockService(),
       super(const SpeedWaiting());

  final Recording recording;

  /// Done once the start has made its pictures ready, as the live start does.
  final Future<void> picturesReady;
  final WakelockService wakelock;
  final double Function() now;

  static const _rounds = 2;

  var _runs = 0;
  SpeedHalt? _halt;
  Orientation? _held;

  static Orientation get _orientation {
    final size =
        WidgetsBinding.instance.platformDispatcher.views.first.physicalSize;
    return size.width > size.height
        ? Orientation.landscape
        : Orientation.portrait;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden) {
      _halt ??= const SpeedHalt(SpeedCopy.hidden);
    }
  }

  @override
  void didChangeMetrics() {
    if (_orientation != _held) _halt ??= const SpeedHalt(SpeedCopy.turned);
  }

  Future<void> start() async {
    if (value is SpeedPlaying) return;
    _halt = null;
    _held = _orientation;
    final binding = WidgetsBinding.instance..addObserver(this);
    unawaited(wakelock.enable(this));
    try {
      final result = await _play(++_runs);
      tellPage(jsonEncode(result.toJson()));
      value = SpeedDone(result);
    } catch (e) {
      final halt = e is SpeedHalt ? e : SpeedHalt(SpeedCopy.stuck, '$e');
      tellPage(jsonEncode({'stopped': '$halt'}));
      value = SpeedBroken(halt);
    } finally {
      binding.removeObserver(this);
      unawaited(wakelock.disable(this));
    }
  }

  Future<SpeedResult> _play(int run) async {
    await picturesReady;
    final period = await _ownPeriod();
    final visit = visitFacts();
    final rounds = <SpeedRound>[
      for (var i = 0; i < _rounds; i++) await _round(period),
    ];
    return SpeedResult(rounds: rounds, period: period, run: run, visit: visit);
  }

  Future<SpeedRound> _round(double period) async {
    final table = RecordedTable(recording);
    late final SpeedScript script;
    final pacing = FieldPacing(
      now: now,
      screenAt: (at) => script.at(at)?.name ?? '',
      movesAt: (_) => const [],
      stats: () => SpeedStats(period),
    );
    script = SpeedScript(
      table: table,
      hand: Hand(now: now, onMoved: pacing.pointerMoved),
      now: now,
      halted: () => _halt,
    );
    final made = {for (final moment in Moment.values) moment: 0.0};
    void timed(List<FrameTiming> batch) {
      pacing.timings(batch);
      for (final timing in batch) {
        final begun = timing.timestampInMicroseconds(FramePhase.buildStart);
        if (script.at(begun / 1000) case final moment?) {
          final ms = timing.totalSpan.inMicroseconds / 1000;
          made[moment] = math.max(made[moment]!, ms);
        }
      }
    }

    final scheduler = SchedulerBinding.instance..addTimingsCallback(timed);
    pacing.install();
    try {
      value = SpeedPlaying(table);
      await script.opening();
      final ready = PaintingBinding.instance.imageCache.currentSize;
      await script.play();
      return SpeedRound(
        moments: {
          for (final moment in Moment.values)
            moment:
                (pacing.screens[moment.name] as SpeedStats? ??
                      SpeedStats(period))
                  ..longestToMake = made[moment]!,
        },
        restless: script.restless,
        picturesReady: ready,
        missed: table.missed,
      );
    } finally {
      pacing.uninstall();
      scheduler.removeTimingsCallback(timed);
    }
  }

  /// The time between two of the screen's own turns, at rest: the middle one
  /// of a second's.
  Future<double> _ownPeriod() async {
    final turns = <double>[];
    final done = Completer<void>();
    eachPicture((now) {
      turns.add(now);
      if (now - turns.first < 1000) return true;
      done.complete();
      return false;
    });
    await done.future;
    final gaps = [
      for (var i = 1; i < turns.length; i++) turns[i] - turns[i - 1],
    ]..sort();
    return gaps[gaps.length ~/ 2];
  }
}
