import 'package:flutter/foundation.dart';

import '../../core/config/env.dart';
import '../../core/perf/beacon.dart';
import '../../core/perf/field_beacon.dart';
import '../../core/perf/field_recorder.dart';
import '../../core/perf/perf.dart';
import '../../core/perf/perf_env.dart';
import '../../core/perf/perf_records.dart';
import '../../core/update/build_id.dart';
import 'control_kind.dart';

/// Switches the quiet field recorder on, web only, called once before the
/// app runs, on a build with a commit (the live app): it draws nothing, and
/// a summary at each game's end (and of the play before a hidden tab) goes
/// to the server (`FieldBeacon`). A build with no commit (a local run, the
/// tests) stays off and sends nothing.
///
/// Nothing here can stop the app: anything that throws leaves the recorder
/// off.
void startPerfField() {
  if (!kIsWeb || !quietField) return;
  try {
    perfPrepare();
    final url = '${Env.apiUrl}/observe/summary/';
    final delivery = deliveryFor(url);
    final (beacon, _) = startQuietField(
      now: perfNow,
      send: delivery.enqueue,
      environment: perfEnvironment,
      resourceTiming: perfResourceTiming,
      sent: perfClearResourceTimings,
    );
    watchField(beacon, delivery);
  } catch (_) {
    Perf.recorder = const PerfOff();
  }
}

/// The quiet recorder and its beacon, switched on: the live app's, and a
/// test run's with `--dart-define=FIELD_QUIET=true` (`test/flutter_test_config.dart`,
/// `test_e2e/flutter_test_config.dart`: every screen and the harness with it
/// on). Returns the beacon and what switches both off.
(FieldBeacon, void Function()) startQuietField({
  required double Function() now,
  required bool Function(String summary) send,
  Map<String, Object?> Function()? environment,
  NetTiming? Function(String url, double after)? resourceTiming,
  void Function()? sent,
}) {
  final recorder = FieldRecorder(
    now: now,
    controlAt: controlAt,
    resourceTiming: resourceTiming,
  )..install();
  Perf.recorder = recorder;
  final beacon = FieldBeacon(
    recorder: recorder,
    commit: BuildId.mine,
    send: send,
    environment: environment,
    sent: sent,
  );
  recorder.screenChanged = beacon.screenShown;
  recorder.disconnected = beacon.offline;
  return (
    beacon,
    () {
      beacon.dispose();
      recorder.uninstall();
      Perf.recorder = const PerfOff();
    },
  );
}

/// The quiet mode: on for a build with a commit; `--dart-define=FIELD_QUIET=true`
/// switches it on in a build without one (`just phone-frames`, to measure
/// what it costs).
const bool quietField =
    bool.fromEnvironment('FIELD_QUIET') ||
    (BuildId.mine != BuildId.local && BuildId.mine != '');
