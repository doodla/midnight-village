import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../core/perf/field_pacing.dart';
import '../../core/perf/perf_env.dart';
import '../../core/wakelock/wakelock_service.dart';
import '../../design_system/copy/copy.dart';
import '../../design_system/primitives/board_pieces.dart';
import '../../design_system/primitives/small_picture.dart';
import 'hand.dart';
import 'page_stub.dart' if (dart.library.js_interop) 'page_web.dart';
import 'recorded_table.dart';
import 'recording.dart';
import 'speed_result.dart';
import 'speed_scope.dart';
import 'speed_script.dart';
import 'speed_trial.dart';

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

/// The trial loads the page again for its next game.
class SpeedLoading extends SpeedState {
  const SpeedLoading();
}

class SpeedTrialDone extends SpeedState {
  const SpeedTrialDone();
}

class SpeedBroken extends SpeedState {
  const SpeedBroken(this.halt);

  final SpeedHalt halt;
}

/// One visit's speed runs: two rounds of the recorded game each, the first four
/// moments of both before the rest of either.
class SpeedRun extends ValueNotifier<SpeedState> with WidgetsBindingObserver {
  SpeedRun({
    required this.load,
    required this.picturesReady,
    WakelockService? wakelock,
    this.now = perfNow,
    this.pacing = FieldPacing.new,
    this.trial,
    required this.letters,
    this.effects = drawEffects,
  }) : wakelock = wakelock ?? PluginWakelockService(),
       super(switch (trial) {
         SpeedTrial(brokenOff: true) => const SpeedBroken(
           SpeedHalt(SpeedCopy.brokenOff),
         ),
         SpeedTrial(over: true) => const SpeedTrialDone(),
         _ => const SpeedWaiting(),
       }) {
    _touches.addGlobalRoute(_felt);
  }

  final _touches = GestureBinding.instance.pointerRouter;

  @override
  void dispose() {
    _touches.removeGlobalRoute(_felt);
    super.dispose();
  }

  /// Reads the recorded game; asked again at Start if it did not come.
  final Future<Recording> Function() load;

  /// Done once the start has made its pictures ready, as the live start does.
  final Future<void> picturesReady;
  final WakelockService wakelock;
  final double Function() now;
  final FieldPacing Function({
    required double Function() now,
    required String Function(double at) screenAt,
    required Iterable<String> Function(double at) movesAt,
    List<double> intervals,
  })
  pacing;

  /// `/speed?trial=1` in place of the whole run.
  final SpeedTrial? trial;

  /// The names' letters on the table, which the small picture draws too.
  final TextStyle letters;

  /// The trial's small picture.
  final Future<List<double>> Function({
    required TextStyle letters,
    required double Function() now,
    required bool Function() held,
    required void Function() halted,
  })
  effects;

  /// From one point on, each game of the trial rests this long before its table.
  static const restsFor = Duration(seconds: 3);

  /// The small picture is given up after this, and the trial with it.
  static const effectsWithin = Duration(seconds: 30);

  static const loadWithin = Duration(seconds: 10);

  Recording? _recording;
  var _runs = 0;
  var _on = false;
  SpeedHalt? _halt;

  /// The real fingers on the glass now.
  final _down = <int>{};
  var _touched = false;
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

  void _felt(PointerEvent event) {
    if (!Hand.isReal(event.pointer)) return;
    if (event is PointerDownEvent) {
      _down.add(event.pointer);
      _touched = true;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _down.remove(event.pointer);
    }
  }

  /// Reads the recorded game before the start page is up, so that Start
  /// starts; the page says so if it does not come.
  Future<void> open() async {
    try {
      await _recorded();
    } on SpeedHalt catch (halt) {
      _breakOff(halt);
    }
  }

  Future<Recording> _recorded() async {
    try {
      return _recording ??= await load().timeout(loadWithin);
    } catch (e) {
      throw SpeedHalt(SpeedCopy.notLoaded, where: '$e');
    }
  }

  void _breakOff(SpeedHalt halt) {
    trial?.end();
    tellPage(jsonEncode({'stopped': '$halt'}));
    value = SpeedBroken(halt);
  }

  Future<void> start() async {
    if (_on || (trial?.leaving ?? false)) return;
    _on = true;
    _halt = null;
    _held = _orientation;
    final binding = WidgetsBinding.instance..addObserver(this);
    unawaited(wakelock.enable(this));
    try {
      if (trial case final trial?) {
        await _try(trial);
      } else {
        final result = await _play();
        tellPage(jsonEncode(result.toJson()));
        value = SpeedDone(result);
      }
    } catch (e) {
      _breakOff(e is SpeedHalt ? e : SpeedHalt(SpeedCopy.stuck, where: '$e'));
    } finally {
      _on = false;
      binding.removeObserver(this);
      unawaited(wakelock.disable(this));
    }
  }

  Future<SpeedResult> _play() async {
    final recording = await _recorded();
    _runs++;
    await picturesReady;
    final period = await _ownPeriod();
    final visit = visitFacts();
    final asked = MediaQueryData.fromView(
      WidgetsBinding.instance.platformDispatcher.views.first,
    );
    final rounds = <SpeedRound>[];
    for (var i = 0; i < 2; i++) {
      rounds.add(await _game(recording, period, rest: false));
    }
    SpeedHalt? stopped;
    try {
      for (var i = 0; i < 2; i++) {
        rounds[i] = rounds[i].and(await _game(recording, period, rest: true));
      }
    } on SpeedHalt catch (halt) {
      stopped = halt;
    }
    return SpeedResult(
      rounds: rounds,
      stopped: stopped,
      period: period,
      run: _runs,
      visit: visit,
      reducedMotion: asked.disableAnimations,
      textScale: asked.textScaler.scale(1),
    );
  }

  /// From Start, loads the page again for the first game; in a page loaded for a
  /// game, plays it.
  Future<void> _try(SpeedTrial trial) async {
    if (!trial.due) {
      trial.begin();
      value = const SpeedLoading();
      return;
    }
    trial.play();
    final recording = await _recorded();
    await picturesReady;
    final period = await _ownPeriod();
    final visit = visitFacts();
    final began = now();
    steppedBoardShadows = trial.changed;
    final pieces = trial.changed
        ? await effects(
            letters: letters,
            now: now,
            held: () => _down.isNotEmpty,
            halted: () {
              if (_halt case final halt?) throw halt;
            },
          ).timeout(
            effectsWithin,
            onTimeout: () =>
                throw _halt ??
                    const SpeedHalt(SpeedCopy.stuck, where: 'small picture'),
          )
        : const <double>[];
    final rest = restsFor.inMilliseconds - (now() - began);
    if (rest > 0) {
      await Future<void>.delayed(Duration(milliseconds: rest.ceil()));
    }
    final waited = now() - began;
    final round = await _game(recording, period, rest: false);
    final asked = MediaQueryData.fromView(
      WidgetsBinding.instance.platformDispatcher.views.first,
    );
    trial.played(
      round,
      period: period,
      waited: waited,
      pieces: pieces,
      visit: visit,
      reducedMotion: asked.disableAnimations,
      textScale: asked.textScaler.scale(1),
    );
    if (!trial.over) {
      value = const SpeedLoading();
      return;
    }
    tellPage(jsonEncode(trial.toJson()));
    value = const SpeedTrialDone();
  }

  /// The recorded game once, from the table on: its first four moments, or the
  /// [rest].
  Future<SpeedRound> _game(
    Recording recording,
    double period, {
    required bool rest,
  }) async {
    _touched = _down.isNotEmpty;
    await storeInMemory(recording);
    final table = RecordedTable(recording);
    late final SpeedScript script;
    final pacing = this.pacing(
      now: now,
      screenAt: (at) => script.at(at)?.name ?? '',
      movesAt: (_) => const [],
      intervals: {PaceStats.sixty, period}.toList(),
    );
    script = SpeedScript(
      table: table,
      hand: Hand(now: now, onMoved: pacing.pointerMoved),
      now: now,
      halted: () => _halt,
    );
    final scheduler = SchedulerBinding.instance
      ..addTimingsCallback(pacing.timings);
    pacing.install();
    try {
      value = SpeedPlaying(table);
      await script.opening();
      final ready = PaintingBinding.instance.imageCache.currentSize;
      await (rest ? script.theRest() : script.firstFour());
      return SpeedRound(
        moments: {
          for (final moment in Moment.values)
            if (Moment.firstFour.contains(moment) != rest)
              moment: pacing.screens[moment.name] ?? PaceStats(),
        },
        restless: script.restless,
        picturesReady: ready,
        missed: table.missed,
        touched: [_touched],
      );
    } catch (e) {
      throw SpeedHalt(
        switch (e) {
          SpeedHalt(:final words) => words,
          _ => _touched ? SpeedCopy.touched : SpeedCopy.stuck,
        },
        where: e is SpeedHalt ? e.where : '$e',
        moment: script.reached ?? (rest ? Moment.scroll : null),
      );
    } finally {
      pacing.uninstall();
      scheduler.removeTimingsCallback(pacing.timings);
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
