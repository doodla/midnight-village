import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'perf.dart';

/// How steadily pictures came while something moved: the time from one
/// finished picture to the next.
class PaceStats {
  /// Longer than this, and a 60-a-second screen showed a picture twice.
  static const lateOver = 25.0;

  /// The time one picture has at 60 a second.
  static const budget = 16.7;

  var pictures = 0;
  double ms = 0;
  var late = 0;
  var over50 = 0;
  var over100 = 0;
  double worst = 0;

  /// Of the [late]: the page took longer than [budget] to build it, and the
  /// drawing worker longer than that to draw it. Both may be true, or neither
  /// (the picture waited for something else).
  var page = 0;
  var drawing = 0;

  void add(double gap, {required double build, required double raster}) {
    pictures++;
    ms += gap;
    if (gap > worst) worst = gap;
    if (gap <= lateOver) return;
    late++;
    if (gap > 50) over50++;
    if (gap > 100) over100++;
    if (build > budget) page++;
    if (raster > budget) drawing++;
  }
}

typedef _Picture = ({int number, double start, double finish});

/// A finger moving without a rest: when it first moved, when the app heard
/// the first and the last move, and the last move's own time.
typedef _Drag = ({double from, double heardFrom, double heardTo, double to});

/// Measures the gaps between pictures, only while something moves:
///
/// - the picture before, as its frame ended, had asked for another (an
///   animation runs), or
/// - a finger moved since and the app asked for a picture of it. From rest,
///   the gap starts at that move, not at the picture before.
///
/// A still screen and a resting finger count nothing. A frame the engine
/// replaced in its queue has no timing: the gap runs across it, as the eye
/// saw it. A gap the page was hidden in is not counted. It only reads what the
/// frames leave behind: it never asks for one.
class FieldPacing {
  FieldPacing({
    required this.now,
    required this.screenAt,
    required this.movesAt,
    this.stats = PaceStats.new,
  });

  final double Function() now;
  final String Function(double at) screenAt;

  /// The declared changes of screen moving at a time (`PhaseChange.name`).
  final Iterable<String> Function(double at) movesAt;

  /// Makes each name's count; the speed run counts more.
  final PaceStats Function() stats;

  final screens = <String, PaceStats>{};
  final changes = <String, PaceStats>{};

  /// Moves further apart than this have a rest between them.
  static const _restsAfter = 50.0;
  static const _keptFrames = 600;
  static const _keptMoments = 64;

  _Picture? _last;
  final _wantedMore = ListQueue<int>();
  final _drags = ListQueue<_Drag>();
  final _away = ListQueue<({double from, double? to})>();

  var _installed = false;
  var _hooked = false;
  AppLifecycleListener? _lifecycle;

  void install() {
    if (_installed) return;
    _installed = true;
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) => quietly(() => _lifecycleIs(state)),
    );
    // Flutter has no way to take one off: [_installed] silences it.
    if (!_hooked) SchedulerBinding.instance.addPersistentFrameCallback(_frame);
    _hooked = true;
  }

  void uninstall() {
    _installed = false;
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  /// Added while the frame is drawn, [_frameEnd] runs after every other
  /// callback of its end, so it sees the pictures those ask for too.
  void _frame(Duration _) {
    if (_installed) SchedulerBinding.instance.addPostFrameCallback(_frameEnd);
  }

  void _frameEnd(Duration _) => quietly(() {
    final binding = SchedulerBinding.instance;
    frameEnded(
      binding.platformDispatcher.frameData.frameNumber,
      wantsMore: binding.hasScheduledFrame,
    );
  });

  void _lifecycleIs(AppLifecycleState state) => switch (state) {
    AppLifecycleState.hidden ||
    AppLifecycleState.paused ||
    AppLifecycleState.detached => hidden(),
    AppLifecycleState.inactive || AppLifecycleState.resumed => shown(),
  };

  void frameEnded(int number, {required bool wantsMore}) {
    if (wantsMore) _keep(_wantedMore, number, _keptFrames);
  }

  /// Called once the app's own handlers have run: what they asked for shows.
  void pointerMoved(PointerMoveEvent event) => fingerMoved(
    event.timeStamp.inMicroseconds / 1000,
    asked: SchedulerBinding.instance.hasScheduledFrame,
  );

  /// A finger that is down moved [at], heard by the app just now, and a
  /// picture is [asked] for. A move that changes nothing on screen (too short
  /// for a drag, or over nothing) is no movement.
  void fingerMoved(double at, {required bool asked}) {
    if (!asked) return;
    final heard = now();
    final last = _drags.lastOrNull;
    if (last != null && at - last.to <= _restsAfter) {
      _drags.removeLast();
      _drags.addLast((
        from: last.from,
        heardFrom: last.heardFrom,
        heardTo: heard,
        to: math.max(at, last.to),
      ));
    } else {
      final drag = (from: at, heardFrom: heard, heardTo: heard, to: at);
      _keep(_drags, drag, _keptMoments);
    }
  }

  void hidden() {
    if (_away.lastOrNull case final away? when away.to == null) return;
    _keep(_away, (from: now(), to: null), _keptMoments);
  }

  void shown() {
    final away = _away.lastOrNull;
    if (away == null || away.to != null) return;
    _away.removeLast();
    _away.addLast((from: away.from, to: now()));
  }

  /// Forgets the counts, not the last picture: a report sent in the middle of
  /// a movement loses no gap.
  void clear() {
    screens.clear();
    changes.clear();
  }

  void timings(List<FrameTiming> batch) {
    final pictures = [...batch]
      ..sort((a, b) => a.frameNumber.compareTo(b.frameNumber));
    for (final timing in pictures) {
      double ms(FramePhase phase) =>
          timing.timestampInMicroseconds(phase) / 1000;
      final picture = (
        number: timing.frameNumber,
        start: ms(FramePhase.buildStart),
        finish: ms(FramePhase.rasterFinish),
      );
      final last = _last;
      if (last != null && picture.number <= last.number) continue;
      final from = last == null ? null : _movingFrom(last, picture);
      if (from != null && picture.finish > from) {
        void count(Map<String, PaceStats> into, String name) => into
            .putIfAbsent(name, stats)
            .add(
              picture.finish - from,
              build: timing.buildDuration.inMicroseconds / 1000,
              raster: timing.rasterDuration.inMicroseconds / 1000,
            );
        count(screens, screenAt(picture.start));
        for (final name in movesAt(picture.start)) {
          count(changes, name);
        }
      }
      _last = picture;
      _forgetBefore(picture);
    }
  }

  /// When the movement that [picture] shows was last up to date on screen, or
  /// null when nothing moved between it and [last].
  double? _movingFrom(_Picture last, _Picture picture) {
    for (final away in _away) {
      final back = away.to;
      if (away.from <= picture.finish && (back == null || back > last.finish)) {
        return null;
      }
    }
    if (_wantedMore.contains(last.number)) return last.finish;
    for (final drag in _drags) {
      if (drag.heardTo > last.start && drag.heardFrom <= picture.start) {
        return math.max(last.finish, drag.from);
      }
    }
    return null;
  }

  void _forgetBefore(_Picture picture) {
    while (_wantedMore.isNotEmpty && _wantedMore.first < picture.number) {
      _wantedMore.removeFirst();
    }
    // The newest stays: the finger may still be moving, the page still away.
    while (_drags.length > 1 && _drags.first.heardTo <= picture.start) {
      _drags.removeFirst();
    }
    while (_away.length > 1 && _away.first.to! <= picture.finish) {
      _away.removeFirst();
    }
  }

  static void _keep<T>(ListQueue<T> queue, T item, int most) {
    queue.addLast(item);
    if (queue.length > most) queue.removeFirst();
  }
}
