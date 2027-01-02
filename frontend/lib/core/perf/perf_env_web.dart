import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart' show kIsWasm;
import 'package:web/web.dart' as web;

import 'drawing_env.dart';
import 'perf_records.dart';

/// The page's own clock (`performance.now()`, ms since the page opened): the
/// clock a pointer event's time stamp and a frame's timings are on.
double perfNow() => web.window.performance.now();

/// What the phone and the browser say about themselves, once. Nothing about
/// the player: no storage, no address, no account.
Map<String, Object?> perfEnvironment() {
  final env = <String, Object?>{};
  void read(String name, Object? Function() what) {
    try {
      env[name] = what();
    } catch (_) {}
  }

  final nav = web.window.navigator;
  read('agent', () => nav.userAgent);
  read('cores', () => nav.hardwareConcurrency);
  read('memory_gb', deviceMemoryGb);
  read('pixel_ratio', () => web.window.devicePixelRatio);
  read(
    'screen',
    () => '${web.window.screen.width}x${web.window.screen.height}',
  );
  read('window', () => '${web.window.innerWidth}x${web.window.innerHeight}');
  Object? isolated;
  Object? startFailed;
  try {
    isolated = web.window.crossOriginIsolated;
  } catch (_) {}
  try {
    startFailed = (web.window as JSObject)
        .getProperty<JSAny?>(wasmStartFailedFlag.toJS)
        .dartify();
  } catch (_) {}
  env.addAll(
    drawingEnv(wasm: kIsWasm, isolated: isolated, startFailed: startFailed),
  );
  read('main_bundle_ms', () => _loaded(RegExp(r'main\.dart\.(js|wasm)$')));
  read('engine_ms', () => _loaded(RegExp(r'(canvaskit|skwasm)\.wasm$')));
  read('page_ready_ms', () {
    final nav = web.window.performance.getEntriesByType('navigation').toDart;
    if (nav.isEmpty) return null;
    return (nav.first as web.PerformanceNavigationTiming)
        .domContentLoadedEventEnd
        .round();
  });
  return env;
}

/// The phone's memory as Chrome rounds it (0.25 to 8 on a phone); null where
/// the browser does not say.
double? deviceMemoryGb() {
  try {
    return (web.window.navigator as JSObject)
        .getProperty<JSNumber?>('deviceMemory'.toJS)
        ?.toDartDouble;
  } catch (_) {
    return null;
  }
}

/// Lets the browser keep a record of every request of a long game (it keeps
/// 250 by default, then drops new ones).
void perfPrepare() {
  try {
    web.window.performance.setResourceTimingBufferSize(5000);
  } catch (_) {}
}

/// The browser's own record of the request to [url] that started after
/// [after] (`NetTiming`). Without `Timing-Allow-Origin` the browser gives
/// the parts between as 0, read here as unknown.
NetTiming? perfResourceTiming(String url, double after) {
  try {
    // From the newest back, as far as `after`: a polled address has many
    // records, and this one is among the last.
    final entries = web.window.performance
        .getEntriesByName(url, 'resource')
        .toDart;
    NetTiming? found;
    for (var i = entries.length - 1; i >= 0; i--) {
      final timing = entries[i] as web.PerformanceResourceTiming;
      if (timing.startTime < after) break;
      if (timing.responseEnd > 0) {
        double? at(double ms) => ms > 0 ? ms : null;
        final lookup = at(timing.domainLookupStart);
        final connected = at(timing.connectEnd);
        found = (
          start: timing.startTime,
          end: timing.responseEnd,
          setup: lookup != null && connected != null
              ? connected - lookup
              : null,
          requestAt: at(timing.requestStart),
          firstByteAt: at(timing.responseStart),
        );
      }
    }
    return found;
  } catch (_) {}
  return null;
}

/// Forgets the browser's records of finished requests (the quiet mode, at
/// each summary it sends: the record does not grow over an evening).
void perfClearResourceTimings() {
  try {
    web.window.performance.clearResourceTimings();
  } catch (_) {}
}

/// When the file matching [name] had arrived (ms since the page opened),
/// from the browser's own record of what it loaded.
int? _loaded(RegExp name) {
  for (final entry
      in web.window.performance.getEntriesByType('resource').toDart) {
    final timing = entry as web.PerformanceResourceTiming;
    if (name.hasMatch(Uri.parse(timing.name).path)) {
      return timing.responseEnd.round();
    }
  }
  return null;
}
