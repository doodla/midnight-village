import 'dart:async';
import 'dart:ui' show FrameTiming;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/perf/on_glass.dart';

// The web page's own name field goes only when the table is on the glass:
// gone with the frame's end, the app's own first page stood there in between.

FrameTiming _drawn(int frame) => FrameTiming(
  vsyncStart: 0,
  buildStart: 0,
  buildFinish: 0,
  rasterStart: 0,
  rasterFinish: 0,
  rasterFinishWallTime: 0,
  frameNumber: frame,
);

void main() {
  testWidgets('waits for the frame to be drawn, not for its end', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox());
    final platform = tester.platformDispatcher;
    var seen = false;
    unawaited(onGlass().then((_) => seen = true));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(seen, isFalse, reason: 'its frame has ended and is being drawn');

    final frame = platform.frameData.frameNumber;
    platform.onReportTimings!([_drawn(frame - 1)]);
    await tester.pump(const Duration(milliseconds: 100));
    expect(seen, isFalse, reason: 'the frame before it was drawn');

    platform.onReportTimings!([_drawn(frame)]);
    await tester.pump(const Duration(milliseconds: 100));
    expect(seen, isTrue);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a slow phone is waited for, an engine that never says so is '
      'not', (tester) async {
    await tester.pumpWidget(const SizedBox());
    var seen = false;
    unawaited(onGlass().then((_) => seen = true));
    for (var second = 0; second < 15; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(seen, isFalse, reason: 'its first picture may take seconds');
    for (var second = 0; second < 10; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(seen, isTrue);
  });
}
