import 'dart:async';

import 'package:flutter/scheduler.dart';

/// Done once the next frame is on the glass. [SchedulerBinding.endOfFrame] is
/// earlier, by a third of a second for a new screen on the web: the frame is
/// worked out, and its drawing still under way.
///
/// [atMost] is for a phone whose engine never says so.
Future<void> onGlass({Duration atMost = const Duration(seconds: 2)}) async {
  final scheduler = SchedulerBinding.instance;
  int? frame;
  var shown = false;
  void timed(List<FrameTiming> timings) {
    final wanted = frame;
    shown = shown || wanted != null && timings.last.frameNumber >= wanted;
  }

  // Before the frame: the engine times only the frames begun while it is asked.
  scheduler.addTimingsCallback(timed);
  final waited = Stopwatch()..start();
  try {
    do {
      // Again until it is said: the engine tells of its frames in batches, and
      // a batch goes out only with a later frame.
      scheduler.ensureVisualUpdate();
      await scheduler.endOfFrame;
      frame ??= scheduler.platformDispatcher.frameData.frameNumber;
    } while (!shown && waited.elapsed < atMost);
  } finally {
    scheduler.removeTimingsCallback(timed);
  }
}
