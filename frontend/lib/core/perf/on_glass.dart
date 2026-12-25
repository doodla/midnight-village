import 'dart:async';

import 'package:flutter/scheduler.dart';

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
