import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// The engine's reports of the frames it has drawn, held back: the test's
/// own engine draws too, at its own time. Made once the listener under test
/// is there; the test says when the frames so far are drawn ([tell]).
class DrawnFrames {
  DrawnFrames.held(this._tester)
    : _engine = _tester.binding.platformDispatcher {
    _report = _engine.onReportTimings;
    _engine.onReportTimings = null;
    addTearDown(() => _engine.onReportTimings = _report);
  }

  final WidgetTester _tester;
  final ui.PlatformDispatcher _engine;
  late final ui.TimingsCallback? _report;

  /// Runs [act], in which the app may add a listener of its own: Flutter
  /// asserts that the one held here is in place then, and an assert would end
  /// a wait as if the frame had been drawn. What [act] set going runs its
  /// first steps too, with no turn of the clock for the engine's own report.
  Future<void> listening(Future<void> Function() act) async {
    _engine.onReportTimings = _report;
    await act();
    await _tester.runAsync(() async {});
    _engine.onReportTimings = null;
  }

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
