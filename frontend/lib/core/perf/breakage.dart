import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../api/api_exception.dart';
import 'perf.dart';

/// Runs the app so that whatever breaks in it is counted ([Perf.recorder]),
/// and goes on as if nobody had listened: on the web, to the page's own
/// uncaught errors, which the checks in a browser watch.
///
/// Flutter's own errors (a build, a layout, a tap's handler) come to
/// [FlutterError.onError]; all others come to the zone. Not to
/// `PlatformDispatcher.onError`: the web's engine keeps that callback and never
/// calls it (`engine/platform_dispatcher.dart`).
void hearBreakage(Future<void> Function() app) => runZonedGuarded(
  () {
    final before = FlutterError.onError;
    FlutterError.onError = (details) {
      Perf.recorder.broke(whereOf(details), whatOf(details.exception));
      before?.call(details);
    };
    unawaited(app());
  },
  (error, stack) {
    Perf.recorder.broke(BrokeWhere.async, whatOf(error));
    Zone.current.handleUncaughtError(error, stack);
  },
);

/// Where it was heard: the server's `vocabulary.ERROR_WHERE`.
enum BrokeWhere { widgets, rendering, gestures, scheduler, async, other }

/// What kind of error it is: the server's `vocabulary.ERROR_WHAT`.
enum BrokeWhat {
  type,
  range,
  state,
  format,
  unsupported,
  request,
  flutter,
  other,
}

/// Where Flutter heard it. Its own names for a library vary ("widgets
/// library", "widget library", "gesture").
BrokeWhere whereOf(FlutterErrorDetails details) {
  final library = details.library ?? '';
  return switch (library) {
    _ when library.startsWith('widget') => BrokeWhere.widgets,
    _ when library.startsWith('rendering') => BrokeWhere.rendering,
    _ when library.startsWith('gesture') => BrokeWhere.gestures,
    _ when library.startsWith('scheduler') => BrokeWhere.scheduler,
    _ => BrokeWhere.other,
  };
}

/// Which kind of error it is, by class: a release build has no class names.
/// `request` is a failed request nobody waited for, as the services throw it
/// ([ApiException]) or as it came.
BrokeWhat whatOf(Object error) => switch (error) {
  TypeError() || NoSuchMethodError() => BrokeWhat.type,
  RangeError() => BrokeWhat.range,
  StateError() => BrokeWhat.state,
  FormatException() => BrokeWhat.format,
  UnsupportedError() => BrokeWhat.unsupported,
  DioException() || ApiException() => BrokeWhat.request,
  FlutterError() => BrokeWhat.flutter,
  _ => BrokeWhat.other,
};
