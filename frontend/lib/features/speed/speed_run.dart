import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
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
import 'speed_scope.dart';
import 'speed_script.dart';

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

/// One visit's speed runs: two rounds of the recorded game each, the first four
/// moments of both before the rest of either.
class SpeedRun extends ValueNotifier<SpeedState> with WidgetsBindingObserver {
  SpeedRun({
    required this.load,
    required this.picturesReady,
    WakelockService? wakelock,
    this.now = perfNow,
    this.pacing = FieldPacing.new,
  }) : wakelock = wakelock ?? PluginWakelockService(),
       super(const SpeedWaiting());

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

  static const loadWithin = Duration(seconds: 10);

  Recording? _recording;
  var _runs = 0;
  var _on = false;
  SpeedHalt? _halt;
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
    if (event is PointerDownEvent && Hand.isReal(event.pointer)) {
      _touched = true;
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
    tellPage(jsonEncode({'stopped': '$halt'}));
    value = SpeedBroken(halt);
  }

  Future<void> start() async {
    if (_on) return;
    _on = true;
    _halt = null;
    _held = _orientation;
    final binding = WidgetsBinding.instance..addObserver(this);
    final touches = GestureBinding.instance.pointerRouter
      ..addGlobalRoute(_felt);
    unawaited(wakelock.enable(this));
    try {
      final result = await _play();
      tellPage(jsonEncode(result.toJson()));
      value = SpeedDone(result);
    } catch (e) {
      _breakOff(e is SpeedHalt ? e : SpeedHalt(SpeedCopy.stuck, where: '$e'));
    } finally {
      _on = false;
      binding.removeObserver(this);
      touches.removeGlobalRoute(_felt);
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
    final plays = [
      for (final rest in const [false, false, true, true])
        await _game(recording, period, rest: rest),
    ];
    return SpeedResult(
      rounds: [plays[0].and(plays[2]), plays[1].and(plays[3])],
      period: period,
      run: _runs,
      visit: visit,
      reducedMotion: asked.disableAnimations,
      textScale: asked.textScaler.scale(1),
    );
  }

  /// The recorded game once, from the table on: its first four moments, or the
  /// [rest].
  Future<SpeedRound> _game(
    Recording recording,
    double period, {
    required bool rest,
  }) async {
    _touched = false;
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
        touched: _touched,
      );
    } on SpeedHalt {
      rethrow;
    } catch (e) {
      throw SpeedHalt(
        _touched ? SpeedCopy.touched : SpeedCopy.stuck,
        where: '$e',
        moment: script.reached,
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
