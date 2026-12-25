import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../logging/app_logger.dart';
import 'perf.dart';

/// Runs the app so that whatever breaks in it is counted ([Perf.recorder]),
/// and goes on to the console as before.
///
/// Flutter's own errors (a build, a layout, a tap's handler) come to
/// [FlutterError.onError]; all others come to the zone. Not to
/// `PlatformDispatcher.onError`: the web's engine keeps that callback and never
/// calls it (3.50.1, `engine/platform_dispatcher.dart`).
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
    logger.e('Nothing caught this', error: error, stackTrace: stack);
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
/// `request` is a failed request nobody waited for.
BrokeWhat whatOf(Object error) => switch (error) {
  TypeError() || NoSuchMethodError() => BrokeWhat.type,
  RangeError() => BrokeWhat.range,
  StateError() => BrokeWhat.state,
  FormatException() => BrokeWhat.format,
  UnsupportedError() => BrokeWhat.unsupported,
  DioException() => BrokeWhat.request,
  FlutterError() => BrokeWhat.flutter,
  _ => BrokeWhat.other,
};
