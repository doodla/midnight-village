import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:midnight_village/core/perf/field_pacing.dart';
import 'package:midnight_village/design_system/primitives/small_picture.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/features/speed/recording.dart';
import 'package:midnight_village/features/speed/speed_run.dart';
import 'package:midnight_village/features/speed/speed_trial.dart';

import '../../helpers/fake_wakelock_service.dart';

String recordedText() => File(Recording.asset).readAsStringSync();

/// The number of the frame being pumped: in a test the engine gives every frame
/// the same one.
var _frame = 0;

class _Numbered extends FieldPacing {
  _Numbered({
    required super.now,
    required super.screenAt,
    required super.movesAt,
    super.intervals,
    this.onPicture,
  });

  final void Function(String moment)? onPicture;

  @override
  void frameEnded(int number, {required bool wantsMore}) {
    super.frameEnded(_frame, wantsMore: wantsMore);
    onPicture?.call(screenAt(now()));
  }
}

Future<void> pumpSpeedUntil(WidgetTester tester, bool Function() over) async {
  for (var i = 0; i < 20000 && !over(); i++) {
    // A picture is decoded outside the test's own clock.
    if (i % 5 == 0) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
    }
    _frame++;
    await tester.pump(const Duration(milliseconds: 16));
    final at = tester.binding.clock.now().microsecondsSinceEpoch;
    tester.binding.platformDispatcher.onReportTimings?.call([
      FrameTiming(
        vsyncStart: at,
        buildStart: at,
        buildFinish: at + 2000,
        rasterStart: at + 2000,
        rasterFinish: at + 9000,
        rasterFinishWallTime: at + 9000,
        frameNumber: _frame,
      ),
    ]);
  }
}

void asAPhone(
  WidgetTester tester, [
  Size size = const Size(411, 914),
  double ratio = 2.625,
]) {
  tester.view
    ..physicalSize = size * ratio
    ..devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
}

/// [onPicture] is called after each picture of a game with the moment it
/// belongs to ('' between two).
SpeedRun speedRun(
  WidgetTester tester, {
  void Function(String moment)? onPicture,
  Future<Recording> Function()? load,
  FakeWakelockService? wakelock,
  SpeedTrial? trial,
  Future<List<double>> Function({
        required TextStyle letters,
        required double Function() now,
        required bool Function() held,
        required void Function() halted,
      })
      effects =
      drawEffects,
}) {
  final run = SpeedRun(
    load: load ?? () async => Recording.parse(recordedText()),
    picturesReady: Future.value(),
    wakelock: wakelock ?? FakeWakelockService(),
    now: () => tester.binding.clock.now().microsecondsSinceEpoch / 1000,
    pacing:
        ({
          required now,
          required screenAt,
          required movesAt,
          intervals = const [],
        }) => _Numbered(
          now: now,
          screenAt: screenAt,
          movesAt: movesAt,
          intervals: intervals,
          onPicture: onPicture,
        ),
    trial: trial,
    letters: SkinId.fallback.skin.typography.nameSmall,
    effects: effects,
  );
  addTearDown(run.dispose);
  return run;
}
