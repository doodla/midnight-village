import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'perf.dart';

/// The slots of one length a movement went through, and those no picture
/// came in.
class SlotCount {
  var due = 0;
  var missed = 0;
}

/// How steadily pictures came while something moved: the time from one
/// finished picture to the next, and the screen's slots they filled. The
/// slots say how smooth it was (1 - [missed] / [due]); [late] and [worst]
/// say how it hitched.
class PaceStats {
  /// One slot of a 60-a-second screen.
  static const sixty = 1000 / 60;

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

  /// Of the [late]: the page's own frame took longer than [budget], and the
  /// drawing longer than that from sent to back. A page too busy to take the
  /// picture back makes the drawing long too. Both may be true, or neither
  /// (the picture waited for something else).
  var page = 0;
  var drawing = 0;

  /// By the slot's length in ms.
  final slots = <double, SlotCount>{};
  int get due => slots[sixty]?.due ?? 0;
  int get missed => slots[sixty]?.missed ?? 0;

  /// A picture came [ahead] slots of [length] after the one before: it fills
  /// the last of them. None when it came in the same slot.
  void fill(double length, int ahead) {
    final count = slots.putIfAbsent(length, SlotCount.new);
    count.due += ahead;
    if (ahead > 1) count.missed += ahead - 1;
  }

  /// [build] is the page's time for the picture's frame.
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

/// Slots of [length] laid over one run of movement, from its first picture.
///
/// A picture belongs to the slot whose middle it is nearest. The first one is
/// often slow, and no screen shows exactly 60 a second: so the middles settle
/// on where the run's pictures come, quickly at first, then by [_follow].
class _Slots {
  _Slots(this.length, this._middle);

  /// Enough for a screen 1 % off [length]; a slower one misses slots.
  static const _follow = 0.02;

  final double length;
  double _middle;
  var _pictures = 1;

  /// How many slots after the last picture's [finish] came.
  int ahead(double finish) {
    final ahead = math.max(0, ((finish - _middle) / length).round());
    _middle += ahead * length;
    _middle += (finish - _middle) * math.max(1 / ++_pictures, _follow);
    return ahead;
  }
}

/// A frame as it ended on the page: when, and whether it wanted another.
typedef _Frame = ({int number, double end, bool wantsMore});

typedef _Picture = ({int number, double start, double finish});

/// A finger moving without a rest: when it first moved, when the app heard
/// the first and the last move, and the last move's own time.
typedef _Drag = ({double from, double heardFrom, double heardTo, double to});

/// Measures the gaps between pictures, only while something moves:
///
/// - the picture before, as its frame ended, had asked for another (an
///   animation runs), or
/// - it is the first of a movement: its own frame asked for another. From
///   rest, the gap starts as its frame does; or
/// - a finger moved since and the app asked for a picture of it. From rest,
///   the gap starts at that move, not at the picture before.
///
/// A still screen and a resting finger count nothing. A frame the engine
/// replaced in its queue has no timing: the gap runs across it, as the eye
/// saw it. A gap the page was hidden in is not counted, nor the first picture
/// a page shows. A picture counts under the screen shown when its frame began,
/// so the one a change opens with can count under the screen being left. It
/// only reads what the frames leave behind: it never asks for one.
class FieldPacing {
  FieldPacing({
    required this.now,
    required this.screenAt,
    required this.movesAt,
    this.intervals = const [PaceStats.sixty],
  });

  final double Function() now;
  final String Function(double at) screenAt;

  /// The declared changes of screen moving at a time (`PhaseChange.name`).
  final Iterable<String> Function(double at) movesAt;

  /// The lengths of slot to count ([PaceStats.slots]).
  final List<double> intervals;

  final screens = <String, PaceStats>{};
  final changes = <String, PaceStats>{};

  /// Moves further apart than this have a rest between them.
  static const _restsAfter = 50.0;
  static const _keptFrames = 600;
  static const _keptMoments = 64;

  _Picture? _last;
  final _frames = ListQueue<_Frame>();
  List<_Slots>? _slots;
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
    if (!_hooked) SchedulerBinding.instance.addPersistentFrameCallback(_drawn);
    _hooked = true;
  }

  void uninstall() {
    _installed = false;
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  /// Added while the frame is drawn, [_frameEnd] runs after every other
  /// callback of its end, so it sees the pictures those ask for too.
  void _drawn(Duration _) {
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
    final frame = (number: number, end: now(), wantsMore: wantsMore);
    _keep(_frames, frame, _keptFrames);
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
      if (from == null || picture.finish <= from) {
        _slots = null;
      } else {
        final end = _frame(picture.number)?.end ?? picture.start;
        final ahead = _aheads(from, picture, rested: from > last!.finish);
        void count(Map<String, PaceStats> into, String name) {
          final stats = into.putIfAbsent(name, PaceStats.new)
            ..add(
              picture.finish - from,
              build: end - picture.start,
              raster: timing.rasterDuration.inMicroseconds / 1000,
            );
          for (final (i, length) in intervals.indexed) {
            stats.fill(length, ahead[i]);
          }
        }

        count(screens, screenAt(picture.start));
        // A change begins while its first picture is built.
        for (final name in {...movesAt(picture.start), ...movesAt(end)}) {
          count(changes, name);
        }
      }
      _last = picture;
      _forgetBefore(picture);
    }
  }

  _Frame? _frame(int number) =>
      _frames.where((frame) => frame.number == number).lastOrNull;

  /// How many slots of each of [intervals] after the picture before (or,
  /// [rested], after the movement began) [picture] came.
  List<int> _aheads(double from, _Picture picture, {required bool rested}) {
    if (!rested) {
      final slots = _slots ??= [for (final i in intervals) _Slots(i, from)];
      return [for (final slot in slots) slot.ahead(picture.finish)];
    }
    _slots = [for (final i in intervals) _Slots(i, picture.finish)];
    final took = picture.finish - from;
    return [for (final i in intervals) math.max(1, (took / i).round())];
  }

  /// When the movement that [picture] shows was last up to date on screen, or
  /// null when nothing moved between it and [last], or the page was hidden.
  double? _movingFrom(_Picture last, _Picture picture) {
    final from = _movedFrom(last, picture);
    if (from == null) return null;
    final hidden = _away.any(
      (away) => away.from <= picture.finish && (away.to ?? from + 1) > from,
    );
    return hidden ? null : from;
  }

  double? _movedFrom(_Picture last, _Picture picture) {
    if (_frame(last.number)?.wantsMore ?? false) return last.finish;
    for (final drag in _drags) {
      if (drag.heardTo > last.start && drag.heardFrom <= picture.start) {
        return math.max(last.finish, drag.from);
      }
    }
    final starts = _frames.any(
      (f) =>
          f.wantsMore && f.number > last.number && f.number <= picture.number,
    );
    return starts ? math.max(last.finish, picture.start) : null;
  }

  void _forgetBefore(_Picture picture) {
    while (_frames.isNotEmpty && _frames.first.number < picture.number) {
      _frames.removeFirst();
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
