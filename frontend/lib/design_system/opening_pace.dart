import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'primitives/art_precache.dart';
import 'skin/art_set.dart';

/// Completes once a frame that shows [picture] has been drawn: not built, or
/// handed over to be drawn, but reported by the engine as drawn. [read]: its
/// bytes are in, or failed. A picture that cannot be read or decoded costs
/// that picture: the frame after it is known is waited for instead. It gives
/// up when [stop] says so.
///
/// The engine reports the frames it has drawn in batches, when a later one
/// ends (on the web, 100 ms after the batch before), so frames are asked for
/// until this one is in a batch: a still screen makes none by itself.
Future<void> pictureDrawn(
  ArtImage picture, {
  required Future<bool> read,
  required double Function() devicePixelRatio,
  required AssetBundle bundle,
  required bool Function() stop,
}) => _drawn(stop, () async {
  if (!await read) return;
  while (!stop() &&
      !await decodedByScreen(
        picture,
        devicePixelRatio: devicePixelRatio(),
        bundle: bundle,
      )) {
    await SchedulerBinding.instance.endOfFrame;
  }
});

/// Completes once the next frame has been drawn, by the same report, or
/// [stop] says so.
Future<void> frameDrawn({required bool Function() stop}) =>
    _drawn(stop, () async {});

Future<void> _drawn(bool Function() stop, Future<void> Function() ready) async {
  final scheduler = SchedulerBinding.instance;
  int? reported;
  void report(List<FrameTiming> frames) => reported = frames.last.frameNumber;
  // From the first frame: one begun with nobody listening is not reported.
  scheduler.addTimingsCallback(report);
  try {
    await ready();
    if (stop()) return;
    await scheduler.endOfFrame;
    final showing = scheduler.platformDispatcher.frameData.frameNumber;
    while (!stop() && (reported == null || reported! < showing)) {
      await scheduler.endOfFrame;
    }
  } finally {
    scheduler.removeTimingsCallback(report);
  }
}

/// Whether a finger is on the screen, from its touches.
class FingerWatch {
  FingerWatch() {
    GestureBinding.instance.pointerRouter.addGlobalRoute(_touched);
  }

  final _down = <int>{};
  Completer<void>? _lifted;

  void _touched(PointerEvent event) {
    if (event is PointerDownEvent) {
      _down.add(event.pointer);
      _lifted ??= Completer<void>();
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _down.remove(event.pointer);
      if (_down.isEmpty) {
        _lifted?.complete();
        _lifted = null;
      }
    }
  }

  /// Completes when no finger is down and what the last one did has had its
  /// frame; at once when none is.
  Future<void> lifted() async {
    while (_lifted != null) {
      await _lifted!.future;
      await SchedulerBinding.instance.endOfFrame;
    }
  }

  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_touched);
    _lifted?.complete();
    _lifted = null;
  }
}
