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
  testWidgets('a still web page gets a later draw and waits for a report', (
    tester,
  ) async {
    final raster = Completer<void>();
    var shown = false;
    unawaited(waitForWebRaster(raster.future).then((_) => shown = true));
    await tester.pumpWidget(const SizedBox());
    var draws = 0;
    tester.binding.addPostFrameCallback((_) => draws++);
    await tester.pump(const Duration(milliseconds: 149));
    expect(draws, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(draws, 1);
    expect(shown, isFalse);
    raster.complete();
    await tester.pump();
    expect(shown, isTrue);
    tester.binding.addPostFrameCallback((_) => draws++);
    await tester.pump(const Duration(seconds: 30));
    expect(draws, 1);
  });

  testWidgets('ordinary frames take the place of requested web draws', (
    tester,
  ) async {
    final raster = Completer<void>();
    final picture = waitForWebRaster(raster.future);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const SizedBox(width: 1));
    var extra = false;
    tester.binding.addPostFrameCallback((_) => extra = true);
    await tester.pump(const Duration(milliseconds: 150));
    expect(extra, isFalse);
    raster.complete();
    await tester.pump();
    await picture;
    await tester.pump(const Duration(seconds: 30));
    expect(extra, isFalse);
  });

  testWidgets('a missing report cannot keep requesting frames', (tester) async {
    final raster = Completer<void>();
    var shown = false;
    unawaited(waitForWebRaster(raster.future).then((_) => shown = true));
    await tester.pumpWidget(const SizedBox());
    var draws = 0;
    for (final ms in [150, 300, 600, 1200, 2400, 4800, 9600]) {
      final before = draws;
      tester.binding.addPostFrameCallback((_) => draws++);
      await tester.pump(Duration(milliseconds: ms));
      expect(draws, before + 1);
    }
    tester.binding.addPostFrameCallback((_) => draws++);
    await tester.pump(const Duration(seconds: 30));
    expect(draws, 7);
    expect(shown, isFalse);
    raster.complete();
    await tester.pump();
    expect(shown, isTrue);
  });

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
