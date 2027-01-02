import 'perf_records.dart';

final _clock = Stopwatch()..start();

/// Off the web: a clock from the app's start (the recorder is web only; tests
/// bring their own clock).
double perfNow() => _clock.elapsedMicroseconds / 1000;

Map<String, Object?> perfEnvironment() => const {};

double? deviceMemoryGb() => null;

void perfPrepare() {}

NetTiming? perfResourceTiming(String url, double after) => null;

void perfClearResourceTimings() {}
