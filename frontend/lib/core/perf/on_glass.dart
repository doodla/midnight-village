import 'dart:async';

import 'package:flutter/scheduler.dart';

/// The web engine only flushes its timing batch on a draw more than 100 ms
/// after the previous batch. A still page under the name field can wait
/// forever. Ask for a later frame if there wasn't one already. The report
/// itself is still the only signal that a picture has been rasterized.
Future<void> waitForWebRaster(Future<void> rasterized) async {
  final scheduler = SchedulerBinding.instance;
  Timer? next;
  var waiting = true;
  void watch(int milliseconds) {
    if (!waiting || milliseconds > 9600) return;
    var drew = false;
    scheduler.addPostFrameCallback((_) => drew = true);
    next = Timer(Duration(milliseconds: milliseconds), () {
      // Leave busy screens alone. Back off while a slow picture is drawing.
      if (drew) {
        watch(milliseconds * 2);
      } else {
        scheduler.addPostFrameCallback((_) => watch(milliseconds * 2));
        scheduler.ensureVisualUpdate();
      }
    });
  }

  scheduler.addPostFrameCallback((_) => watch(150));
  try {
    await rasterized;
  } finally {
    waiting = false;
    next?.cancel();
  }
}

/// Done once the next frame is on the glass. [SchedulerBinding.endOfFrame] is
/// earlier, by a third of a second for a new screen on the web: the frame is
/// worked out, and its drawing still under way.
///
/// A phone still loading the app takes seconds over its first picture: this
/// waits for the picture, not for a time. [atMost] is only for an engine that
/// never says so.
Future<void> onGlass({Duration atMost = const Duration(seconds: 20)}) async {
  final scheduler = SchedulerBinding.instance;
  int? frame;
  var shown = false;
  void timed(List<FrameTiming> timings) {
    final wanted = frame;
    shown = shown || wanted != null && timings.last.frameNumber >= wanted;
  }

  // Before the frame: the engine times only the frames begun while it is asked.
  scheduler.addTimingsCallback(timed);
  Duration? from;
  try {
    while (true) {
      scheduler.ensureVisualUpdate();
      await scheduler.endOfFrame;
      frame ??= scheduler.platformDispatcher.frameData.frameNumber;
      final now = scheduler.currentSystemFrameTimeStamp;
      if (shown || now - (from ??= now) >= atMost) return;
      // Again until it is said: the engine tells of its frames in batches, and
      // a batch goes out only with a later frame. Not at once: on a slow phone
      // every frame asked for holds up the one waited for.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (shown) return;
    }
  } finally {
    scheduler.removeTimingsCallback(timed);
  }
}
