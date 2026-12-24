import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// The engine's reports of the frames it has drawn, held back: the test's
/// own engine draws too, at its own time. Made once the listener under test
/// is there; the test says when the frames so far are drawn ([tell]).
class DrawnFrames {
  DrawnFrames.held(WidgetTester tester)
    : _engine = tester.binding.platformDispatcher {
    _report = _engine.onReportTimings;
    _engine.onReportTimings = null;
    addTearDown(() => _engine.onReportTimings = _report);
  }

  final ui.PlatformDispatcher _engine;
  late final ui.TimingsCallback? _report;

  void tell() => _report?.call([
    ui.FrameTiming(
      vsyncStart: 0,
      buildStart: 0,
      buildFinish: 0,
      rasterStart: 0,
      rasterFinish: 0,
      rasterFinishWallTime: 0,
      frameNumber: _engine.frameData.frameNumber,
    ),
  ]);
}
